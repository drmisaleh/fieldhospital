import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';

/// The point of Stage 3: two open charts must not touch each other's state.
///
/// Before sessions existed, the per-encounter binding guards were single fields
/// on one global controller, so a second open patient either short-circuited a
/// bind the first still needed or replaced its stream outright. These tests
/// pin that two sessions are genuinely independent.
/// See docs/patient-tabs-design.md §2.2.
void main() {
  late PatientRepository repo;

  setUp(() {
    repo = PatientRepository(MockDatabaseService());
    Get.put<PatientRepository>(repo);
  });

  tearDown(Get.reset);

  PatientSessionController sessionFor(String patientId) =>
      PatientSessionController(patientId: patientId, repo: repo)..onInit();

  group('two charts are independent', () {
    test('each tracks its own bound encounter', () {
      final a = sessionFor('p1')..bindEncounterVitals('enc-a');
      final b = sessionFor('p2')..bindEncounterVitals('enc-b');
      addTearDown(() {
        a.onClose();
        b.onClose();
      });

      expect(a.boundVitalsEncounterId, 'enc-a');
      expect(
        b.boundVitalsEncounterId,
        'enc-b',
        reason: 'one slot could not hold two encounters; this is the old bug',
      );
    });

    test('binding one chart does not short-circuit the other', () {
      // The old guard was a single field: after chart A bound `enc-1`, chart B
      // asking for `enc-1` returned early and never got a stream.
      final a = sessionFor('p1')..bindEncounterClinicalEntries('enc-1');
      final b = sessionFor('p2')..bindEncounterClinicalEntries('enc-1');
      addTearDown(() {
        a.onClose();
        b.onClose();
      });

      expect(a.boundClinicalEntriesEncounterId, 'enc-1');
      expect(b.boundClinicalEntriesEncounterId, 'enc-1');
    });

    test('per-patient lists are separate objects', () {
      final a = sessionFor('p1');
      final b = sessionFor('p2');
      addTearDown(() {
        a.onClose();
        b.onClose();
      });

      expect(identical(a.selectedPatientEncounters, b.selectedPatientEncounters),
          isFalse);
      expect(identical(a.selectedEncounterVitals, b.selectedEncounterVitals),
          isFalse);
      expect(identical(a.selectedPatient, b.selectedPatient), isFalse);
    });

    test('re-binding the same encounter is a no-op', () {
      final a = sessionFor('p1')..bindEncounterVitals('enc-a');
      addTearDown(a.onClose);

      a.bindEncounterVitals('enc-a');

      expect(a.boundVitalsEncounterId, 'enc-a');
    });

    test('moving a chart to another encounter re-points its binding', () {
      final a = sessionFor('p1')..bindEncounterVitals('enc-a');
      addTearDown(a.onClose);

      a.bindEncounterVitals('enc-b');

      expect(a.boundVitalsEncounterId, 'enc-b');
    });
  });

  group('the detached session', () {
    test('stays empty and refuses to bind', () {
      // A screen reading `selected*` with no chart focused must see nothing —
      // never the last patient looked at. See docs/patient-tabs-design.md §5.1.
      final detached = PatientSessionController.detached(repo: repo)..onInit();
      addTearDown(detached.onClose);

      expect(detached.isDetached, isTrue);
      expect(detached.selectedPatient.value, isNull);
      expect(detached.selectedPatientEncounters, isEmpty);
    });

    test('still binds encounter streams, so encounter-only routes work', () {
      // `/encounter-details/e1` names no patient, and the encounter list that
      // would resolve one may still be loading. Refusing to bind here left
      // those screens blank — a regression this pins against.
      final detached = PatientSessionController.detached(repo: repo)..onInit();
      addTearDown(detached.onClose);

      detached.bindEncounterVitals('enc-a');

      expect(detached.boundVitalsEncounterId, 'enc-a');
      expect(detached.selectedPatient.value, isNull,
          reason: 'patient-scoped state must stay empty even so');
    });
  });

  group('registry lifecycle', () {
    test('hands back the same session for one patient', () {
      final registry = Get.put(PatientSessionRegistry());

      expect(identical(registry.session('p1'), registry.session('p1')), isTrue);
      expect(identical(registry.session('p1'), registry.session('p2')), isFalse);
    });

    test('release disposes the session so its streams stop', () {
      final registry = Get.put(PatientSessionRegistry());
      registry.session('p1');
      expect(registry.has('p1'), isTrue);

      registry.release('p1');

      expect(registry.has('p1'), isFalse);
    });

    test('current falls back to the empty session when nothing is focused', () {
      final registry = Get.put(PatientSessionRegistry());
      registry.session('p1');

      expect(registry.current.isDetached, isTrue);

      registry.focus('p1');
      expect(registry.current.patientId, 'p1');

      registry.focus(null);
      expect(registry.current.isDetached, isTrue,
          reason: 'unfocusing must not leave the last patient readable');
    });

    test('asking about drafts never creates a session', () {
      // The tab strip asks this while building each chip. Creating a session
      // there would run onInit and open that patient's Supabase subscriptions
      // from inside a widget build; their first emissions then rebuild the
      // routed page mid-layout, which threw
      // "A _RenderLayoutBuilder was mutated in _RenderLayoutBuilder.performLayout"
      // whenever a tab was dragged.
      final registry = Get.put(PatientSessionRegistry());

      expect(registry.hasUnsavedDrafts('never-opened'), isFalse);
      expect(
        registry.has('never-opened'),
        isFalse,
        reason: 'querying drafts must not open a chart',
      );
    });

    test('reports drafts for a chart that is actually open', () {
      final registry = Get.put(PatientSessionRegistry());
      final session = registry.session('p1');
      expect(registry.hasUnsavedDrafts('p1'), isFalse);

      session.drafts.form('vitals:e1').setValue('hr', '96');

      expect(registry.hasUnsavedDrafts('p1'), isTrue);
    });

    test('releasing the focused chart unfocuses it', () {
      final registry = Get.put(PatientSessionRegistry());
      registry.session('p1');
      registry.focus('p1');

      registry.release('p1');

      expect(registry.currentPatientId.value, isNull);
      expect(registry.current.isDetached, isTrue);
    });
  });
}
