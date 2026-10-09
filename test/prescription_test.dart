import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/drug_product.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_discharges.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_prescriptions.dart';
import 'package:icrc_fieldhospital/data/models/prescription_sheet.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/prescription_print.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/widgets/dispensing_label.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_queue.dart';
import 'package:icrc_fieldhospital/data/models/prescription.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/prescription_form_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/unified_medication_form_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';

final _start = DateTime(2026, 9, 14, 9);

MedicationOrder _order({
  String id = 'rx1',
  String dose = '500',
  String unit = 'mg',
  MedicationSchedule schedule = const MedicationSchedule(
    kind: ScheduleKind.fixedInterval,
    intervalHours: 8,
  ),
  MedicationCourse course = const MedicationCourse(
    kind: CourseKind.duration,
    durationDays: 7,
  ),
  MedicationOrderKind kind = MedicationOrderKind.prescription,
  PrescriptionSupply? supply = PrescriptionSupply.pharmacy,
}) => MedicationOrder(
  id: id,
  patientId: 'p1',
  encounterId: 'e1',
  planId: 'plan1',
  medicationId: 'Amoxicillin',
  medicationName: 'Amoxicillin',
  dose: dose,
  unit: unit,
  route: 'PO',
  schedule: schedule,
  course: course,
  startAt: _start,
  createdAt: _start,
  updatedAt: _start,
  orderKind: kind,
  supplySource: kind == MedicationOrderKind.prescription ? supply : null,
);

const _amoxicillin = DrugProduct(
  genericName: 'Amoxicillin',
  form: DrugForm.capsule,
  strength: '500 mg',
  doseUnit: 'mg',
  routes: ['PO'],
  dispensingUnit: 'capsule',
);
const _paracetamol = DrugProduct(
  genericName: 'Paracetamol',
  form: DrugForm.tablet,
  strength: '500 mg',
  doseUnit: 'mg',
  routes: ['PO'],
  dispensingUnit: 'tablet',
);
const _gentamicin = DrugProduct(
  genericName: 'Gentamicin',
  form: DrugForm.injection,
  strength: '40 mg/mL (2 mL)',
  doseUnit: 'mg',
  routes: ['IM', 'IV'],
  dispensingUnit: 'ampoule',
);
const _syrup = DrugProduct(
  genericName: 'Amoxicillin',
  form: DrugForm.oralLiquid,
  strength: '125 mg/5 mL',
  doseUnit: 'mg',
  routes: ['PO'],
  dispensingUnit: 'bottle',
);

void main() {
  group('MedicationOrder kind', () {
    test(
      'an order is administered unless it says otherwise, and says so in its map',
      () {
        final order = _order(kind: MedicationOrderKind.administered);
        expect(order.isPrescription, isFalse);
        // The plan functions insert through jsonb_populate_record: a key
        // left out arrives null, not as the column's default.
        expect(order.toMap()['orderKind'], 'administered');
        expect(order.toMap().containsKey('supplySource'), isFalse);
        final restored = MedicationOrder.fromMap(order.toMap());
        expect(restored.orderKind, MedicationOrderKind.administered);
        expect(restored.supplySource, isNull);
      },
    );

    test('a prescription round-trips with who supplies it', () {
      final restored = MedicationOrder.fromMap(
        _order(supply: PrescriptionSupply.outside).toMap(),
      );
      expect(restored.isPrescription, isTrue);
      expect(restored.supplySource, PrescriptionSupply.outside);
      expect(
        restored.copyWith(dose: '250').supplySource,
        PrescriptionSupply.outside,
      );
      expect(restored.copyWith(supplySource: null).supplySource, isNull);
    });

    test('knows when its course runs out', () {
      expect(_order().prescriptionEndsAt, _start.add(const Duration(days: 7)));
      final tenDoses = _order(
        schedule: const MedicationSchedule(
          kind: ScheduleKind.fixedInterval,
          intervalHours: 12,
        ),
        course: const MedicationCourse(
          kind: CourseKind.doseCount,
          maxDoseCount: 10,
        ),
      );
      expect(tenDoses.prescriptionEndsAt, _start.add(const Duration(days: 5)));
      expect(
        _order(
          course: const MedicationCourse(kind: CourseKind.untilDiscontinued),
        ).prescriptionEndsAt,
        isNull,
      );
    });

    test('counts doses a day from its schedule', () {
      expect(
        const MedicationSchedule(
          kind: ScheduleKind.fixedInterval,
          intervalHours: 6,
        ).dosesPerDay,
        4,
      );
      expect(
        const MedicationSchedule(
          kind: ScheduleKind.daily,
          timesPerDay: 3,
        ).dosesPerDay,
        3,
      );
      expect(
        const MedicationSchedule(
          kind: ScheduleKind.fixedTimes,
          clockTimes: ['08:00', '20:00'],
        ).dosesPerDay,
        2,
      );
      expect(
        const MedicationSchedule(
          kind: ScheduleKind.prn,
          maxDosesPer24h: 4,
        ).dosesPerDay,
        4,
      );
      expect(
        const MedicationSchedule(kind: ScheduleKind.prn).dosesPerDay,
        isNull,
      );
      expect(
        const MedicationSchedule(kind: ScheduleKind.oneTime).dosesPerDay,
        isNull,
      );
    });
  });

  group('PrescriptionQuantity', () {
    test('what cannot be split is rounded up dose by dose, not only for the course', () {
      const enoxaparin = DrugProduct(
        genericName: 'Enoxaparin',
        form: DrugForm.injection,
        strength: '40 mg/mL (1 mL)',
        doseUnit: 'mg',
        routes: ['SC'],
        dispensingUnit: 'syringe',
      );
      final q = PrescriptionQuantity.estimate(
        _order(
          dose: '60',
          schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24),
          course: const MedicationCourse(kind: CourseKind.duration, durationDays: 14),
        ),
        enoxaparin,
      )!;
      expect(q.quantity, 28, reason: 'two syringes a dose; 21 left the patient short');
      // A tablet can be halved: 750 mg of 500 mg tablets is a tablet and a half.
      final half = PrescriptionQuantity.estimate(_order(dose: '750'), _paracetamol)!;
      expect(half.quantity, 32, reason: '1.5 tablets x 21 doses = 31.5, rounded up once');
    });

    test('500 mg every 8 hours for 7 days is 21 capsules', () {
      final q = PrescriptionQuantity.estimate(_order(), _amoxicillin)!;
      expect(q.quantity, 21);
      expect(q.unit, 'capsule');
      expect(q.days, 7);
      expect(q.label, '21 capsule for 7 days');
    });

    test(
      'converts the dose to the strength\'s unit: 1 g four times a day of 500 mg tablets',
      () {
        final q = PrescriptionQuantity.estimate(
          _order(
            dose: '1',
            unit: 'g',
            schedule: const MedicationSchedule(
              kind: ScheduleKind.daily,
              timesPerDay: 4,
            ),
            course: const MedicationCourse(
              kind: CourseKind.duration,
              durationDays: 3,
            ),
          ),
          _paracetamol,
        )!;
        expect(q.quantity, 24);
        expect(q.unit, 'tablet');
      },
    );

    test('a dose in tablets needs no product', () {
      final q = PrescriptionQuantity.estimate(
        _order(
          dose: '2',
          unit: 'tablets',
          schedule: const MedicationSchedule(
            kind: ScheduleKind.fixedInterval,
            intervalHours: 12,
          ),
          course: const MedicationCourse(
            kind: CourseKind.duration,
            durationDays: 5,
          ),
        ),
        null,
      )!;
      expect(q.quantity, 20);
      expect(q.unit, 'tablets');
    });

    test('counts ampoules from a concentration and volume', () {
      final q = PrescriptionQuantity.estimate(
        _order(
          dose: '80',
          schedule: const MedicationSchedule(
            kind: ScheduleKind.fixedInterval,
            intervalHours: 24,
          ),
          course: const MedicationCourse(
            kind: CourseKind.duration,
            durationDays: 5,
          ),
        ),
        _gentamicin,
      )!;
      expect(q.quantity, 5);
      expect(q.unit, 'ampoule');
    });

    test('a dose count at half a tablet a dose', () {
      final q = PrescriptionQuantity.estimate(
        _order(
          dose: '250',
          schedule: const MedicationSchedule(
            kind: ScheduleKind.fixedInterval,
            intervalHours: 12,
          ),
          course: const MedicationCourse(
            kind: CourseKind.doseCount,
            maxDoseCount: 10,
          ),
        ),
        _paracetamol,
      )!;
      expect(q.quantity, 5);
      expect(q.days, 5);
    });

    test('PRN counts up to its ceiling, and nothing without one', () {
      final capped = _order(
        dose: '1',
        unit: 'tablets',
        schedule: const MedicationSchedule(
          kind: ScheduleKind.prn,
          maxDosesPer24h: 4,
        ),
        course: const MedicationCourse(
          kind: CourseKind.duration,
          durationDays: 3,
        ),
      );
      expect(PrescriptionQuantity.estimate(capped, null)!.quantity, 12);
      final uncapped = _order(
        dose: '1',
        unit: 'tablets',
        schedule: const MedicationSchedule(kind: ScheduleKind.prn),
        course: const MedicationCourse(
          kind: CourseKind.duration,
          durationDays: 3,
        ),
      );
      expect(PrescriptionQuantity.estimate(uncapped, null), isNull);
    });

    test(
      'leaves the quantity to the pharmacist when it can\'t be worked out',
      () {
        expect(
          PrescriptionQuantity.estimate(_order(), _syrup),
          isNull,
          reason: 'dispensed by the bottle',
        );
        expect(
          PrescriptionQuantity.estimate(
            _order(
              course: const MedicationCourse(
                kind: CourseKind.untilDiscontinued,
              ),
            ),
            _amoxicillin,
          ),
          isNull,
          reason: 'no end',
        );
        expect(
          PrescriptionQuantity.estimate(_order(unit: 'units'), _amoxicillin),
          isNull,
          reason: 'units do not convert',
        );
        expect(
          PrescriptionQuantity.estimate(_order(), null),
          isNull,
          reason: 'mg with no product',
        );
      },
    );
  });

  group('A prescription stays off the MAR', () {
    final administered = _order(
      id: 'a1',
      kind: MedicationOrderKind.administered,
    );

    test('it gets no dose slots, where an administered order does', () {
      expect(
        MedicationSchedulerService.calculateDoseOccurrences(_order()),
        isEmpty,
      );
      expect(
        MedicationSchedulerService.calculateDoseOccurrences(administered),
        isNotEmpty,
      );
    });

    test('the chart projection leaves it out', () {
      final proj = MedicationSchedulerService.projectChart(
        orders: [_order(), administered],
        marRecords: const [],
        referenceTime: _start.add(const Duration(hours: 1)),
      );
      expect(proj.activeOrders.map((o) => o.id), ['a1']);
    });

    test('it completes when its course runs out', () {
      bool done(MedicationOrder o, Duration after) =>
          MedicationSchedulerService.checkAndCompleteOrderCourse(
            o,
            const [],
            const [],
            referenceTime: _start.add(after),
          );
      final tenDoses = _order(
        schedule: const MedicationSchedule(
          kind: ScheduleKind.fixedInterval,
          intervalHours: 12,
        ),
        course: const MedicationCourse(
          kind: CourseKind.doseCount,
          maxDoseCount: 10,
        ),
      );
      expect(done(tenDoses, const Duration(days: 4)), isFalse);
      expect(done(tenDoses, const Duration(days: 5)), isTrue);
      expect(
        done(
          _order(
            course: const MedicationCourse(kind: CourseKind.untilDiscontinued),
          ),
          const Duration(days: 90),
        ),
        isFalse,
      );
    });

    test('the pharmacy\'s ward queue leaves it out', () {
      expect(PharmacyQueue.isQueued(_order()), isFalse);
      expect(PharmacyQueue.isQueued(administered), isTrue);
    });
  });

  group('Continue at home', () {
    test(
      'a medicine given here goes home as a prescription on the same regimen',
      () {
        final given = _order(
          id: 'a1',
          kind: MedicationOrderKind.administered,
        ).copyWith(drugProductId: 'dp_amx', formulation: '500 mg capsule');
        expect(Prescriptions.canContinueAtHome(given), isTrue);
        final rx = Prescriptions.continueAtHome(
          given,
          days: 5,
          supply: PrescriptionSupply.pharmacy,
          now: _start,
        );
        expect(rx.id, isEmpty);
        expect(rx.isPrescription, isTrue);
        expect(rx.supplySource, PrescriptionSupply.pharmacy);
        expect(rx.drugProductId, 'dp_amx');
        expect(rx.formulation, '500 mg capsule');
        expect(rx.dose, '500');
        expect(rx.schedule.intervalHours, 8);
        expect(rx.course.durationDays, 5);
        expect(rx.startAt, _start);
      },
    );

    test('a one-off dose, an infusion or a prescription cannot', () {
      expect(
        Prescriptions.canContinueAtHome(
          _order(
            kind: MedicationOrderKind.administered,
            schedule: const MedicationSchedule(kind: ScheduleKind.oneTime),
          ),
        ),
        isFalse,
      );
      expect(
        Prescriptions.canContinueAtHome(
          _order(
            kind: MedicationOrderKind.administered,
            schedule: const MedicationSchedule(kind: ScheduleKind.continuous),
          ),
        ),
        isFalse,
      );
      expect(Prescriptions.canContinueAtHome(_order()), isFalse);
    });

    test('nor a drug given IV or IM; a self-injected SC one can', () {
      MedicationOrder given(String route) =>
          _order(kind: MedicationOrderKind.administered).copyWith(route: route);
      expect(Prescriptions.canContinueAtHome(given('IV')), isFalse);
      expect(Prescriptions.canContinueAtHome(given('IM')), isFalse);
      expect(Prescriptions.canContinueAtHome(given('SC')), isTrue);
    });

    test('writes the line a disposition keeps', () {
      final rx = _order().copyWith(formulation: '500 mg capsule');
      expect(
        Prescriptions.takeHomeLine(rx),
        'Amoxicillin 500 mg capsule 500 mg PO Q8H x 7 days',
      );
    });
  });

  group("The pharmacy's take-home list", () {
    final at = DateTime(2026, 9, 14, 12);
    final goingHome = DispositionActionOrder(
      id: 'd1',
      patientId: 'p1',
      encounterId: 'e1',
      planId: 'plan1',
      createdAt: at,
      updatedAt: at,
      disposition: EncounterDisposition.dischargeHome,
      status: 'ordered',
    );

    test(
      "lists the visit's pharmacy prescriptions, not doses given here nor those filled outside",
      () {
        final list = PharmacyDischarge.build(
          dispositions: [goingHome],
          orders: [
            _order(id: 'given', kind: MedicationOrderKind.administered),
            _order(id: 'rx-pharmacy'),
            _order(id: 'rx-outside', supply: PrescriptionSupply.outside),
          ],
          now: at,
        );
        expect(list.single.lines.map((l) => l.order.id), ['rx-pharmacy']);
      },
    );

    test(
      'lists the live orders of a visit without prescriptions, as before',
      () {
        final list = PharmacyDischarge.build(
          dispositions: [goingHome],
          orders: [_order(id: 'given', kind: MedicationOrderKind.administered)],
          now: at,
        );
        expect(list.single.lines.map((l) => l.order.id), ['given']);
      },
    );
  });

  group("The pharmacy's prescriptions to supply", () {
    final at = DateTime(2026, 9, 14, 12);
    DispenseEvent supplied(
      String orderId,
      DateTime when, {
      String encounterId = 'e1',
    }) => DispenseEvent(
      id: 'ev-$orderId',
      medicationOrderId: orderId,
      patientId: 'p1',
      encounterId: encounterId,
      medicationName: 'Amoxicillin',
      kind: DispenseKind.takeHome,
      quantity: 21,
      unit: 'capsule',
      dispensedBy: 'Pharmacy',
      dispensedAt: when,
    );

    test(
      'lists the pharmacy prescriptions by visit, those still waiting first',
      () {
        final visits = PharmacyPrescriptionVisit.build(
          orders: [
            _order(id: 'rx-e2').copyWith(encounterId: 'e2'),
            _order(id: 'rx-e1'),
            _order(id: 'rx-outside', supply: PrescriptionSupply.outside),
            _order(id: 'given', kind: MedicationOrderKind.administered),
          ],
          events: [
            supplied(
              'rx-e2',
              at.subtract(const Duration(hours: 2)),
              encounterId: 'e2',
            ),
          ],
          patientNames: const {'p1': 'Amina'},
          now: at,
        );
        expect(visits.map((v) => v.encounterId), ['e1', 'e2']);
        expect(visits.first.lines.single.order.id, 'rx-e1');
        expect(visits.first.isWaiting, isTrue);
        expect(visits.first.patientName, 'Amina');
        expect(visits.last.suppliedCount, 1);
        expect(visits.last.isWaiting, isFalse);
      },
    );

    test('a supply more than three days old drops off the list', () {
      final visits = PharmacyPrescriptionVisit.build(
        orders: [_order(id: 'rx')],
        events: [supplied('rx', at.subtract(const Duration(days: 4)))],
        now: at,
      );
      expect(visits, isEmpty);
    });
  });

  group("The patient's prescription sheet", () {
    test('heads the line under the name with the record number', () {
      final p = Patient(
        id: 'p1',
        mrn: '10000011',
        name: 'Amina',
        dateOfBirth: DateTime(1990, 1, 1),
        nationalId: 'N1',
        gender: Gender.female,
        phoneNumbers: const [],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      expect(PrescriptionSheet.patientDetailsOf(p), 'MRN 10000011 · Age ${p.ageString}');
      // Not yet on this device: no placeholder on the patient's paper.
      expect(
        PrescriptionSheet.patientDetailsOf(Patient.fromMap(p.toMap()..remove('mrn'))),
        'Age ${p.ageString}',
      );
      expect(PrescriptionSheet.patientDetailsOf(null), isEmpty);
    });

    test('a dispensing label carries the record number the wristband does', () async {
      final line = TakeHomeLine(order: _order(), product: _amoxicillin);
      final label = DispensingLabel.of(line, patientName: 'Amina', mrn: '10000011');
      expect(label.mrn, '10000011');
      // Not yet on this device: no placeholder on the box.
      expect(DispensingLabel.of(line, patientName: 'Amina').mrn, isNull);
      TestWidgetsFlutterBinding.ensureInitialized();
      final bytes = await dispensingLabelsPdf([label]);
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    });

    final at = DateTime(2026, 9, 14, 12);

    test(
      'says each medicine, how to take it in words, for how long and where from',
      () {
        final sheet = PrescriptionSheet.build(
          patientName: 'Amina',
          patientDetails: 'Age 34',
          visit: 'OPD Visit',
          printedBy: 'Dr Salah',
          prescriptions: [
            _order().copyWith(formulation: '500 mg capsule'),
            _order(
              id: 'rx2',
              dose: '1',
              unit: 'tablets',
              supply: PrescriptionSupply.outside,
              schedule: const MedicationSchedule(
                kind: ScheduleKind.prn,
                maxDosesPer24h: 4,
                prnIndication: 'Pain',
              ),
              course: const MedicationCourse(
                kind: CourseKind.duration,
                durationDays: 3,
              ),
            ).copyWith(medicationName: 'Paracetamol'),
            _order(
              id: 'given',
              kind: MedicationOrderKind.administered,
            ).copyWith(medicationName: 'Ceftriaxone'),
          ],
          supplied: const {'rx1': '21 capsule'},
          printedAt: at,
        );
        expect(sheet.items.map((i) => i.medicine), [
          'Amoxicillin 500 mg capsule',
          'Paracetamol',
        ]);
        final amoxicillin = sheet.items.first;
        expect(amoxicillin.howToTake, '500 mg by mouth, every 8 hours');
        expect(amoxicillin.course, 'For 7 days (until 21 Sep)');
        expect(
          amoxicillin.supply,
          'Given by the hospital pharmacy: 21 capsule',
        );
        final paracetamol = sheet.items.last;
        expect(
          paracetamol.howToTake,
          '1 tablets by mouth, when needed, for pain, no more than 4 times a day',
        );
        expect(paracetamol.supply, 'Fill at a pharmacy outside the hospital');

        // And in Arabic, from the same fields.
        expect(amoxicillin.howToTakeAr, '500 ملغ عن طريق الفم، كل 8 ساعات');
        expect(amoxicillin.courseAr, 'لمدة 7 أيام (حتى 21 سبتمبر)');
        expect(amoxicillin.supplyAr, 'صرفت من صيدلية المستشفى: 21 كبسولة');
        expect(
          paracetamol.howToTakeAr,
          '1 قرص عن طريق الفم، عند الحاجة، بحد أقصى 4 مرات يوميا',
        );
        expect(paracetamol.courseAr, 'لمدة 3 أيام (حتى 17 سبتمبر)');
        expect(paracetamol.supplyAr, 'تصرف من صيدلية خارج المستشفى');
        expect(
          sheet.text,
          contains('Prescription / ${PrescriptionSheet.titleAr}'),
        );
        expect(sheet.text, contains('1. Amoxicillin 500 mg capsule'));
        expect(sheet.text, contains('Printed 14 Sep 2026 12:00 by Dr Salah'));
      },
    );

    test(
      'renders to a PDF with the bundled Arabic font, an Arabic name included',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final bytes = await prescriptionPdf(
          PrescriptionSheet.build(
            patientName: 'أمينة',
            prescriptions: [_order()],
            printedAt: at,
          ),
        );
        expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      },
    );
  });

  group('Prescribing a prescription', () {
    setUp(() {
      Get.reset();
      // The chart's medications are resolved through PatientScope, so the
      // registry has to exist the way it does in the app.
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      Get.put<PatientRepository>(PatientRepository(db));
      Get.put(PatientSessionRegistry());
    });
    const amoxicillin = DrugProduct(
      id: 'dp_amx',
      genericName: 'Amoxicillin',
      form: DrugForm.capsule,
      strength: '500 mg',
      doseUnit: 'mg',
      routes: ['PO'],
      dispensingUnit: 'capsule',
    );
    // Given here only: an IV/IM injection and an infusion.
    const ceftriaxone = DrugProduct(
      id: 'dp_cro',
      genericName: 'Amoxicillin-clavulanate IV',
      form: DrugForm.injection,
      strength: '1.2 g',
      doseUnit: 'g',
      routes: ['IV', 'IM'],
      dispensingUnit: 'vial',
    );
    const amoxInfusion = DrugProduct(
      id: 'dp_amx_inf',
      genericName: 'Amoxicillin infusion',
      form: DrugForm.infusion,
      strength: '1 g/100 mL',
      doseUnit: 'g',
      routes: ['IV'],
      dispensingUnit: 'bag',
    );
    // Self-injected at home.
    const enoxaparin = DrugProduct(
      id: 'dp_enox',
      genericName: 'Enoxaparin',
      form: DrugForm.injection,
      strength: '40 mg/0.4 mL',
      doseUnit: 'mg',
      routes: ['IV', 'SC'],
      dispensingUnit: 'syringe',
    );
    const formulary = [amoxicillin, ceftriaxone, amoxInfusion, enoxaparin];

    /// How often, chosen: a prescription has no frequency until one is.
    Future<void> chooseFrequency(WidgetTester tester, [String label = 'Once a day']) async {
      final field = find.byKey(const Key('rx-frequency'));
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    Future<List<MedicationOrder>> pumpForm(WidgetTester tester, {bool pick = true}) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final submitted = <MedicationOrder>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PrescriptionFormDialog(
              patientId: 'p1',
              encounterId: 'e1',
              planId: 'plan1',
              drugProducts: formulary,
              onSubmit: submitted.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (pick) {
        await tester.enterText(find.byKey(const Key('rx-name')), 'amox');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('drug-option-dp_amx')));
        await tester.pumpAndSettle();
        await chooseFrequency(tester);
      }
      return submitted;
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> save(WidgetTester tester) => tap(tester, find.byKey(const Key('save-prescription')));

    testWidgets('has no given-here choice, schedule type or first dose', (tester) async {
      await pumpForm(tester);
      expect(find.text('Given here'), findsNothing);
      expect(find.text('Schedule Type *'), findsNothing);
      expect(find.textContaining('First dose'), findsNothing);
      expect(find.text('How often *'), findsOneWidget);
    });

    testWidgets('offers only what can be taken at home', (tester) async {
      await pumpForm(tester, pick: false);
      await tester.enterText(find.byKey(const Key('rx-name')), 'amox');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('drug-option-dp_amx')), findsOneWidget);
      expect(find.byKey(const ValueKey('drug-option-dp_cro')), findsNothing, reason: 'IV and IM only');
      expect(find.byKey(const ValueKey('drug-option-dp_amx_inf')), findsNothing, reason: 'an infusion');

      await tester.enterText(find.byKey(const Key('rx-name')), 'enox');
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('drug-option-dp_enox')));
      expect(
        find.descendant(of: find.byKey(const Key('rx-route')), matching: find.text('SC')),
        findsOneWidget,
        reason: 'its home route, not its default IV',
      );
    });

    testWidgets('says when a typed drug is only given here', (tester) async {
      await pumpForm(tester, pick: false);
      await tester.enterText(find.byKey(const Key('rx-name')), 'Amoxicillin infusion');
      await tester.pumpAndSettle();
      expect(find.text('The formulary has this only for use here (IV, IM or infusion)'), findsOneWidget);
    });

    testWidgets('saves the course and who supplies it, and says what to dispense', (tester) async {
      final submitted = await pumpForm(tester);
      await tap(tester, find.byKey(const ValueKey('rx-days-7')));
      await tap(tester, find.byKey(const Key('rx-frequency')));
      await tap(tester, find.text('3 times a day').last);
      expect(find.textContaining('Dispense: 21 capsule for 7 days'), findsOneWidget);

      await save(tester);
      final order = submitted.single;
      expect(order.isPrescription, isTrue);
      expect(order.supplySource, PrescriptionSupply.pharmacy);
      expect(order.medicationName, 'Amoxicillin');
      expect(order.drugProductId, 'dp_amx');
      expect(order.route, 'PO');
      expect(order.dose, '500');
      expect(order.schedule.dosesPerDay, 3);
      expect(order.course.kind, CourseKind.duration);
      expect(order.course.durationDays, 7);
    });

    testWidgets('can be filled outside', (tester) async {
      final submitted = await pumpForm(tester);
      await tap(tester, find.byKey(const ValueKey('rx-days-5')));
      await tap(tester, find.text('Filled outside'));
      await save(tester);
      expect(submitted.single.supplySource, PrescriptionSupply.outside);
    });

    testWidgets('needs the days the course runs', (tester) async {
      final submitted = await pumpForm(tester);
      await save(tester);
      expect(submitted, isEmpty);
      expect(find.text('Enter the days the course runs'), findsOneWidget);
    });

    testWidgets('as needed: what for, and at most how often', (tester) async {
      final submitted = await pumpForm(tester);
      await tap(tester, find.byKey(const Key('rx-frequency')));
      await tap(tester, find.text('As needed').last);
      await tester.enterText(find.byKey(const Key('rx-prn-for')), 'pain');
      await tester.enterText(find.byKey(const Key('rx-prn-max')), '4');
      await tester.enterText(find.byKey(const Key('rx-days')), '3');
      await tester.pumpAndSettle();
      await save(tester);
      final order = submitted.single;
      expect(order.schedule.kind, ScheduleKind.prn);
      expect(order.schedule.prnIndication, 'pain');
      expect(order.schedule.maxDosesPer24h, 4);
      expect(order.course.durationDays, 3);
    });

    testWidgets('a staged prescription opens as it was', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final submitted = <MedicationOrder>[];
      final staged = _order(id: 'rx9', supply: PrescriptionSupply.outside)
          .copyWith(drugProductId: 'dp_amx', instructions: 'after food');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PrescriptionFormDialog(
              patientId: 'p1',
              encounterId: 'e1',
              planId: 'plan1',
              originalOrder: staged,
              drugProducts: formulary,
              onSubmit: submitted.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Every 8 hours'), findsOneWidget);
      await save(tester);
      final order = submitted.single;
      expect(order.id, 'rx9');
      expect(order.supplySource, PrescriptionSupply.outside);
      expect(order.schedule.intervalHours, 8);
      expect(order.course.durationDays, 7);
      expect(order.instructions, 'after food');
    });
  });

  group('The given-here form', () {
    setUp(() {
      Get.reset();
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      Get.put<PatientRepository>(PatientRepository(db));
      Get.put(PatientSessionRegistry());
    });

    testWidgets('orders a medicine given here, with no prescription choice', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final submitted = <MedicationOrder>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UnifiedMedicationFormDialog(
              patientId: 'p1',
              encounterId: 'e1',
              planId: 'plan1',
              drugProducts: const [],
              onSubmit: (order, {changes, adjustmentReason}) => submitted.add(order),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Prescription'), findsNothing);
      expect(find.byKey(const Key('prescription-card')), findsNothing);
      await tester.tap(find.text('Paracetamol'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Activate Medication Order'));
      await tester.pumpAndSettle();
      expect(submitted.single.orderKind, MedicationOrderKind.administered);
      expect(submitted.single.supplySource, isNull);
    });
  });
}
