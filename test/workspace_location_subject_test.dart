import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/models/workspace_tab.dart';

/// Every case below is a real path from AppRouter's route table. Tabs are
/// derived from the location, so if this parser is wrong the wrong patient's
/// tab gets focus — see docs/patient-tabs-design.md §5.1.
void main() {
  group('LocationSubject.parse — workspace screens own no record', () {
    test('sections and portals', () {
      for (final location in const [
        '/dashboard',
        '/patients',
        '/opd-portal',
        '/er-portal',
        '/ot-portal',
        '/inpatient-portal',
        '/lab-portal',
        '/radiology-portal',
        '/user-management',
        '/settings',
        '/profile',
        '/login',
      ]) {
        expect(
          LocationSubject.parse(location),
          LocationSubject.none,
          reason: '$location is a section, not a record',
        );
      }
    });

    test('patient list with a search query is still the list', () {
      expect(LocationSubject.parse('/patients?q=ahmed'), LocationSubject.none);
    });
  });

  group('LocationSubject.parse — patient routes', () {
    test('patient detail', () {
      expect(LocationSubject.parse('/patients/p1').patientId, 'p1');
      expect(LocationSubject.parse('/patients/p1').encounterId, isNull);
    });

    test('patient sub-screens keep the patient', () {
      for (final location in const [
        '/patients/p1/timeline',
        '/patients/p1/anthropometric',
        '/patients/p1/encounters/new',
      ]) {
        expect(LocationSubject.parse(location).patientId, 'p1',
            reason: location);
      }
    });

    test('`encounters/new` is not an encounter id', () {
      expect(LocationSubject.parse('/patients/p1/encounters/new').encounterId,
          isNull);
    });

    test('patient encounter routes carry both ids', () {
      for (final location in const [
        '/patients/p1/encounter/e1',
        '/patients/p1/encounter/e1/vital',
        '/patients/p1/encounter/e1/anthropometric',
        '/patients/p1/encounter/e1/entry',
      ]) {
        final subject = LocationSubject.parse(location);
        expect(subject.patientId, 'p1', reason: location);
        expect(subject.encounterId, 'e1', reason: location);
      }
    });

    test('patient detail with an encounter query parameter', () {
      final subject = LocationSubject.parse('/patients/p1?encounterId=e1');
      expect(subject.patientId, 'p1');
      expect(subject.encounterId, 'e1');
    });
  });

  group('LocationSubject.parse — encounter-only routes', () {
    test('encounter paths resolve to the encounter', () {
      for (final location in const [
        '/encounter/e1',
        '/encounters/e1',
        '/encounter-details/e1',
        '/encounter/e1/vital',
        '/encounters/e1/anthropometric',
        '/encounter-details/e1/vital',
        '/er-end-visit/e1',
      ]) {
        final subject = LocationSubject.parse(location);
        expect(subject.encounterId, 'e1', reason: location);
        expect(subject.patientId, isNull, reason: location);
      }
    });

    test('encounter query forms', () {
      expect(LocationSubject.parse('/encounters?encounterId=e1').encounterId, 'e1');
      expect(
          LocationSubject.parse('/encounter-details?encounterId=e1').encounterId,
          'e1');
      expect(LocationSubject.parse('/er-end-visit?encounterId=e1').encounterId, 'e1');
    });

    test('an empty encounterId is not a record', () {
      expect(LocationSubject.parse('/encounters?encounterId='), LocationSubject.none);
    });
  });

  group('LocationSubject.parse — ER portal nesting', () {
    test('portal encounter', () {
      final subject = LocationSubject.parse('/er-portal/e1');
      expect(subject.encounterId, 'e1');
      expect(subject.patientId, isNull);
    });

    test('portal encounter with a patient prefers the patient as the subject', () {
      final subject = LocationSubject.parse('/er-portal/e1/patient/p1');
      expect(subject.patientId, 'p1');
      expect(subject.encounterId, 'e1');
      // Tab identity follows the patient, so two ER encounters for the same
      // patient collapse into one chart rather than opening two tabs.
      expect(subject.tabId, 'p1');
    });

    test('deeply nested portal route', () {
      final subject =
          LocationSubject.parse('/er-portal/er1/patient/p1/encounter/e2/vital');
      expect(subject.patientId, 'p1');
      // The outer /er-portal/:erEncounterId segment is read first.
      expect(subject.encounterId, 'er1');
      expect(subject.tabId, 'p1');
    });

    test('portal query form used by the router', () {
      expect(LocationSubject.parse('/er-portal?encounterId=e1').encounterId, 'e1');
    });
  });

  group('LocationSubject.parse — record routes get their own tab', () {
    test('surgical dossiers, by either path', () {
      for (final location in const ['/dossier/s1', '/ot-portal/dossier/s1']) {
        final subject = LocationSubject.parse(location);
        expect(subject.kind, TabKind.surgery, reason: location);
        expect(subject.recordId, 's1', reason: location);
        expect(subject.tabId, 's1', reason: location);
      }
    });

    test('lab and radiology requests', () {
      final lab = LocationSubject.parse('/lab-portal/r1');
      expect(lab.kind, TabKind.labRequest);
      expect(lab.recordId, 'r1');

      final radiology = LocationSubject.parse('/radiology-portal/r9');
      expect(radiology.kind, TabKind.radiologyRequest);
      expect(radiology.recordId, 'r9');
    });

    test('the portals themselves stay untabbed navigation', () {
      // Only a record *under* a portal opens a tab; the portal is where you
      // navigate, not something you keep open.
      for (final location in const [
        '/lab-portal',
        '/radiology-portal',
        '/ot-portal',
      ]) {
        expect(LocationSubject.parse(location), LocationSubject.none,
            reason: location);
      }
    });

    test('a record route is not mistaken for a patient chart', () {
      final subject = LocationSubject.parse('/dossier/s1');
      expect(subject.patientId, isNull);
      expect(subject.kind.isChart, isFalse);
    });
  });

  group('kinds', () {
    test('patient and encounter are two views of one chart', () {
      expect(TabKind.patient.isChart, isTrue);
      expect(TabKind.encounter.isChart, isTrue);
    });

    test('records are not charts', () {
      expect(TabKind.surgery.isChart, isFalse);
      expect(TabKind.labRequest.isChart, isFalse);
      expect(TabKind.radiologyRequest.isChart, isFalse);
    });
  });

  group('LocationSubject.tabId', () {
    test('prefers the patient, falls back to the encounter', () {
      expect(
        const LocationSubject(patientId: 'p1', encounterId: 'e1').tabId,
        'p1',
      );
      expect(const LocationSubject(encounterId: 'e1').tabId, 'e1');
      expect(LocationSubject.none.tabId, isNull);
    });
  });
}
