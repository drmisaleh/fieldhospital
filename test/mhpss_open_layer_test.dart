// The MHPSS open layer, and the invariant that makes the next phase safe.
//
// Everything shipped here is designed to be shared: the fact of a contact,
// the risk, the safety plan, and a summary the counsellor writes deliberately
// for the chart. The narrative of what was said has no home yet — not a
// column, not a field, not a text box on any surface — because a narrative
// written before the policy that protects it cannot be unwritten.
//
// So the first group below reads the source and the schema and asserts the
// absence. It is the cheapest test in this file and the one that matters
// most: everything else can be fixed in a later commit, and a leaked
// disclosure cannot.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_catalog.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_episode.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_safety_plan.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_session.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';

final _now = DateTime(2026, 9, 22, 10, 30);

/// The module's availableFor is _anyPatient, so nothing here depends on who.
Patient _anyPatient() => Patient(
      id: 'p1',
      name: 'Test Patient',
      dateOfBirth: DateTime(1990, 1, 1),
      nationalId: 'N-p1',
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: _now,
      updatedAt: _now,
    );

MhpssEpisode _episode({
  MhpssStatus status = MhpssStatus.active,
  MhpssRiskLevel risk = MhpssRiskLevel.none,
  bool confidential = false,
  String? safetyContactId,
  bool consent = false,
  String? summary,
  DateTime? endedAt,
  DateTime? nextContactDue,
}) =>
    MhpssEpisode(
      id: 'ep1',
      patientId: 'p1',
      status: status,
      riskLevel: risk,
      isConfidential: confidential,
      safetyContactId: safetyContactId,
      consentToShareSummary: consent,
      summaryForChart: summary,
      endedAt: endedAt,
      nextContactDue: nextContactDue,
      createdAt: _now,
    );

void main() {
  group('no narrative exists anywhere yet', () {
    test('the session model has no field that could hold one', () {
      final map = MhpssSession(
        id: 's1',
        episodeId: 'ep1',
        patientId: 'p1',
        contactAt: _now,
        createdAt: _now,
      ).toMap();

      for (final key in map.keys) {
        expect(
          key.toLowerCase(),
          isNot(anyOf(
            contains('narrative'),
            contains('note'),
            contains('formulation'),
            equals('notes'),
          )),
          reason: '$key looks like somewhere a narrative could be written',
        );
      }
    });

    test('the migration creates no free-text column on mhpss_sessions', () {
      final sql = File(
        'supabase/migrations/20260922300000_mhpss_open_layer.sql',
      ).readAsStringSync();
      final table = RegExp(
        r'create table if not exists public\.mhpss_sessions \((.*?)\n\);',
        dotAll: true,
      ).firstMatch(sql);
      expect(table, isNotNull,
          reason: 'the mhpss_sessions definition has moved or changed shape');

      final body = table!.group(1)!;
      // has_sealed_note is a boolean flag, not a narrative, and is the one
      // permitted use of the word in this table.
      final offending = RegExp(r'^\s*(\w*(?:note|narrative|comment)\w*)\s+text',
              multiLine: true, caseSensitive: false)
          .allMatches(body)
          .map((m) => m.group(1))
          .toList();
      expect(offending, isEmpty,
          reason: 'a free-text column appeared on the open contact table');
    });

    test('the ER first-aid surface has no free-text field', () {
      // A corridor, a shared tablet and a relative reading over a shoulder is
      // the worst place in the hospital to type a disclosure.
      final src = File(
        'lib/ui/features/patient/widgets/er/er_mhpss_section.dart',
      ).readAsStringSync();
      expect(src, isNot(contains('TextField')));
      expect(src, isNot(contains('TextEditingController')));
    });
  });

  group('the transition table matches the database guard', () {
    test('a referral cannot jump straight to closed', () {
      expect(
          MhpssStatus.referred.canMoveTo(MhpssStatus.closedResolved), isFalse);
      expect(MhpssStatus.referred.canMoveTo(MhpssStatus.engaged), isTrue);
    });

    test('declining support is not a terminus', () {
      // Somebody who says no this week may say yes next week.
      expect(MhpssStatus.closedDeclined.canMoveTo(MhpssStatus.active), isTrue);
    });

    test('every status can still be left, and none loops to itself', () {
      for (final s in MhpssStatus.values) {
        expect(s.next, isNotEmpty, reason: '${s.name} is a dead end');
        expect(s.next, isNot(contains(s)));
      }
    });
  });

  group('risk', () {
    test('not assessed is a value, not an absence', () {
      // Treating silence as safety is how a risk goes unrecorded.
      expect(MhpssRiskLevel.notAssessed.isActionable, isFalse);
      expect(MhpssRiskLevel.none.isActionable, isFalse);
      expect(MhpssRiskLevel.notAssessed, isNot(MhpssRiskLevel.none));
    });

    test('concern and imminent both reach the treating team', () {
      expect(MhpssRiskLevel.concern.isActionable, isTrue);
      expect(MhpssRiskLevel.imminent.isActionable, isTrue);
    });

    test('severity orders a caseload', () {
      expect(MhpssRiskLevel.imminent.severity,
          greaterThan(MhpssRiskLevel.concern.severity));
      expect(MhpssRiskLevel.concern.severity,
          greaterThan(MhpssRiskLevel.none.severity));
    });

    test('a contact knows whether the question was put', () {
      MhpssSession contact(MhpssRiskLevel r) => MhpssSession(
            id: 's1',
            episodeId: 'ep1',
            patientId: 'p1',
            contactAt: _now,
            riskLevel: r,
            createdAt: _now,
          );
      expect(contact(MhpssRiskLevel.notAssessed).riskWasAssessed, isFalse);
      expect(contact(MhpssRiskLevel.none).riskWasAssessed, isTrue);
    });
  });

  group('confidentiality', () {
    test('a hidden episode at real risk must name a safety contact', () {
      // Mirrors mhpss_confidential_risk_needs_contact so the UI can refuse
      // before the database has to.
      expect(
        _episode(confidential: true, risk: MhpssRiskLevel.concern)
            .confidentialityIsValid,
        isFalse,
      );
      expect(
        _episode(
                confidential: true,
                risk: MhpssRiskLevel.concern,
                safetyContactId: 'u9')
            .confidentialityIsValid,
        isTrue,
      );
    });

    test('a hidden episode with no real risk needs no contact', () {
      expect(
        _episode(confidential: true, risk: MhpssRiskLevel.none)
            .confidentialityIsValid,
        isTrue,
      );
    });

    test('confidentiality narrows the audience, it never empties it', () {
      // The property the whole design turns on: there is no combination of
      // flags that hides an episode carrying real risk from everybody.
      for (final risk in MhpssRiskLevel.values) {
        final hidden = _episode(confidential: true, risk: risk);
        if (risk.isActionable) {
          expect(hidden.confidentialityIsValid, isFalse,
              reason: 'a hidden ${risk.name} episode with no named contact '
                  'would be invisible to everyone');
        }
      }
    });

    test('hiding is offered for the concerns where it matters, never forced',
        () {
      expect(MhpssCatalog.suggestsConfidentiality(['sgbv']), isTrue);
      expect(MhpssCatalog.suggestsConfidentiality(['detentionRelated']), isTrue);
      expect(MhpssCatalog.suggestsConfidentiality(['bereavement']), isFalse);
      // Advice only: nothing in the model sets isConfidential from a concern.
      expect(
        _episode().copyWith(
            presentingConcerns: const ['sgbv']).isConfidential,
        isFalse,
      );
    });

    test('an ordinary episode is visible to the treating team', () {
      expect(_episode().isVisibleToTreatingTeam, isTrue);
      expect(_episode(confidential: true).isVisibleToTreatingTeam, isFalse);
    });
  });

  group('consent gates the summary and nothing else', () {
    test('a summary without consent is not a state the model can hold', () {
      final e = _episode(consent: true, summary: 'Coping better');
      expect(e.summaryForChart, 'Coping better');
      expect(e.isSharingSummary, isTrue);

      // No flag needed. Withdrawing consent takes the summary with it,
      // because a caller who has to remember a second field is a caller who
      // will one day forget — and the row left behind would go on being
      // shared with a team the patient had withdrawn it from.
      final withdrawn = e.copyWith(consentToShareSummary: false);
      expect(withdrawn.summaryForChart, isNull);
      expect(withdrawn.isSharingSummary, isFalse);
    });

    test('withdrawConsent says what it does', () {
      final withdrawn =
          _episode(consent: true, summary: 'Coping better').withdrawConsent();
      expect(withdrawn.consentToShareSummary, isFalse);
      expect(withdrawn.summaryForChart, isNull);
    });

    test('consenting again does not bring the old summary back', () {
      final e = _episode(consent: true, summary: 'Coping better')
          .withdrawConsent()
          .copyWith(consentToShareSummary: true);
      expect(e.consentToShareSummary, isTrue);
      expect(e.summaryForChart, isNull,
          reason: 'restoring withdrawn text because a flag was flipped twice '
              'is not a behaviour anybody should have to reason about');
    });

    test('a summary cannot be attached to an episode without consent', () {
      final e = _episode(consent: false).copyWith(summaryForChart: 'sneaky');
      expect(e.summaryForChart, isNull);
    });

    test('a row that somehow carries both is read as neither', () {
      // The database cannot produce this, but an older build's cached row or
      // a hand-written fixture could, and rendering it would show a patient's
      // words to a team they had withdrawn them from.
      final back = MhpssEpisode.fromMap({
        'id': 'ep9',
        'patient_id': 'p1',
        'consent_to_share_summary': false,
        'summary_for_chart': 'should not be readable',
        'created_at': '2026-09-22T10:30:00Z',
      });
      expect(back.summaryForChart, isNull);
      expect(back.isSharingSummary, isFalse);
    });

    test('an empty summary is not a shared one', () {
      expect(_episode(consent: true, summary: '   ').isSharingSummary, isFalse);
    });

    test('risk is carried regardless of consent', () {
      final e = _episode(consent: false, risk: MhpssRiskLevel.imminent);
      expect(e.consentToShareSummary, isFalse);
      expect(e.riskLevel.isActionable, isTrue,
          reason: 'a patient cannot decline to have "do not leave alone" '
              'reach the night nurse');
    });
  });

  group('withdrawal is enforced where every path comes through', () {
    final sql = File(
      'supabase/migrations/20260922800000_consent_withdrawal.sql',
    ).readAsStringSync();

    test('the guard clears the summary on withdrawal', () {
      // Doing this in the app instead would mean a caller has to remember to
      // send two fields, and one caller will eventually not.
      expect(sql, contains('new.summary_for_chart := null'));
      expect(sql, contains('coalesce(old.consent_to_share_summary, false)'));
      expect(sql, contains('not coalesce(new.consent_to_share_summary, false)'));
    });

    test('the withdrawal leaves a trace that she asked', () {
      expect(sql, contains("'field', 'consent_to_share_summary'"));
      expect(sql, contains("'summaryWithdrawn'"));
    });

    test('the check constraint is left alone', () {
      // The guard handles the transition; the constraint still refuses a
      // summary written while consent is already false. Dropping it and
      // relying on the trigger would leave the unguarded case open.
      // Naming it in the prose is fine and intended; changing it is not.
      expect(sql.toLowerCase(), isNot(contains('drop constraint')));
      expect(sql.toLowerCase(), isNot(contains('add constraint')));
      expect(sql.toLowerCase(), isNot(contains('alter table public.mhpss_episodes')));
    });
  });

  group('the safety plan', () {
    MhpssSafetyPlan plan({String? signs, List<SafetyContact> contacts = const []}) =>
        MhpssSafetyPlan(
          id: 'sp1',
          episodeId: 'ep1',
          patientId: 'p1',
          warningSigns: signs,
          contacts: contacts,
          createdAt: _now,
        );

    test('an empty plan is not content', () {
      // An empty row makes a chart look as though somebody has thought about
      // safety when nobody has.
      expect(plan().hasContent, isFalse);
      expect(plan(signs: 'Stops eating').hasContent, isTrue);
      expect(
          plan(contacts: const [SafetyContact(name: 'Sister')]).hasContent,
          isTrue);
    });

    test('a plan nobody has revisited goes stale', () {
      final old = MhpssSafetyPlan(
        id: 'sp1',
        episodeId: 'ep1',
        patientId: 'p1',
        warningSigns: 'x',
        createdAt: DateTime(2026, 7, 1),
      );
      expect(old.isStale(_now), isTrue);
      expect(old.copyWith(reviewedAt: _now).isStale(_now), isFalse);
    });

    test('a contact survives a round trip', () {
      final p = plan(contacts: const [
        SafetyContact(
            name: 'Amina',
            relationship: 'sister',
            whereToFind: 'Block C, tent 14'),
      ]);
      final back = MhpssSafetyPlan.fromMap(p.toMap());
      expect(back.contacts.single.name, 'Amina');
      expect(back.contacts.single.whereToFind, 'Block C, tent 14');
    });
  });

  group('episodes and contacts round-trip', () {
    test('an episode survives, snake_case included', () {
      final back = MhpssEpisode.fromMap({
        'id': 'ep9',
        'patient_id': 'p1',
        'status': 'active',
        'entry_route': 'outreachAfterIncident',
        'presenting_concerns': ['bereavement', 'sleepDisturbance'],
        'risk_level': 'concern',
        'risk_domains': ['selfHarm'],
        'is_confidential': true,
        'safety_contact_id': 'u9',
        'consent_to_share_summary': true,
        'summary_for_chart': 'Supported after a death in the family',
        'created_at': '2026-09-22T10:30:00Z',
      });
      expect(back.entryRoute, MhpssEntryRoute.outreachAfterIncident);
      expect(back.presentingConcerns, hasLength(2));
      expect(back.riskLevel, MhpssRiskLevel.concern);
      expect(back.isConfidential, isTrue);
      expect(back.safetyContactId, 'u9');
      expect(back.confidentialityIsValid, isTrue);
    });

    test('an unknown status or risk falls back rather than throwing', () {
      final back = MhpssEpisode.fromMap({
        'id': 'ep9',
        'patient_id': 'p1',
        'status': 'groupwork',
        'risk_level': 'severe',
        'created_at': '2026-09-22T10:30:00Z',
      });
      expect(back.status, MhpssStatus.referred);
      // Falling back to notAssessed rather than none: an unreadable risk is
      // an unanswered question, not an answered one.
      expect(back.riskLevel, MhpssRiskLevel.notAssessed);
    });

    test('a contact does not write its own sealed-note flag', () {
      final s = MhpssSession(
        id: 's1',
        episodeId: 'ep1',
        patientId: 'p1',
        contactAt: _now,
        hasSealedNote: true,
        createdAt: _now,
      );
      expect(s.toMap().containsKey('hasSealedNote'), isFalse,
          reason: 'a client that could write this could claim a note exists '
              'that does not, or hide one that does');
    });

    test('a contact needs no encounter', () {
      final s = MhpssSession(
        id: 's1',
        episodeId: 'ep1',
        patientId: 'p1',
        contactAt: _now,
        contactType: MhpssContactType.group,
        createdAt: _now,
      );
      expect(s.isFreestanding, isTrue);
    });

    test('an interrupted session still counts as having been seen', () {
      expect(MhpssAttendance.interrupted.wasSeen, isTrue);
      expect(MhpssAttendance.declined.wasSeen, isFalse);
      expect(MhpssAttendance.interrupted, isNot(MhpssAttendance.declined));
    });
  });

  group('the module answers to the care service', () {
    test('MHPSS is offered in all three, unlike physiotherapy', () {
      final def = ClinicalModule.mhpss.definition;
      expect(def.supportsService(ServiceType.er), isTrue,
          reason: 'the ER is where a death is told to a family');
      expect(def.supportsService(ServiceType.opd), isTrue);
      expect(def.supportsService(ServiceType.admission), isTrue);

      expect(
        ClinicalModule.physiotherapy.definition.supportsService(ServiceType.er),
        isFalse,
        reason: 'the asymmetry is the reason these are two modules',
      );
    });

    test('its wire value and tab slug are the ones already stored', () {
      expect(ClinicalModule.mhpss.wire, 'mhpss');
      expect(ClinicalModule.mhpss.definition.tab, EncounterTab.mhpss);
      expect(EncounterTab.mhpss.slug, 'mhpss');
      expect(ClinicalModule.fromWire('mhpss'), ClinicalModule.mhpss);
    });

    test('it never suggests itself from a diagnosis', () {
      // A chart sprouting an MHPSS tab because somebody's diagnosis looked
      // distressing would be the app deciding, in front of whoever is holding
      // the tablet, that this patient needs a counsellor.
      final def = ClinicalModule.mhpss.definition;
      expect(
        def.suggestsFor(_anyPatient(),
            const ModuleSuggestionContext(hasOpenStumpPathway: true)),
        isFalse,
      );
      expect(
        def.suggestsFor(_anyPatient(),
            const ModuleSuggestionContext(hasOpenMhpssEpisode: true)),
        isTrue,
      );
    });
  });
}
