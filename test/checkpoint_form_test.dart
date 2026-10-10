// Checkpoint forms: the shape a form keeps in checkpoint_forms, the rules a
// value is checked against (the same ones save_checkpoint_form_response
// applies), and the mock service holding to the database's guard.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/checkpoint_form.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/surgical_procedure.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

const _stoma = CheckpointFormField(
  key: 'stoma_type',
  label: 'Stoma type',
  type: CheckpointFieldType.singleChoice,
  options: [
    CheckpointFormOption(code: 'loop', label: 'Loop'),
    CheckpointFormOption(code: 'end', label: 'End'),
    CheckpointFormOption(code: 'double_barrel', label: 'Double barrel'),
  ],
);

const _injury = CheckpointFormField(
  key: 'date_of_injury',
  label: 'Date of injury',
  type: CheckpointFieldType.datetime,
  required: true,
);

const _form = CheckpointForm(
  id: 'f1',
  code: 'war_injury',
  name: 'War injury details',
  fields: [_injury, _stoma],
  triggers: [
    CheckpointTrigger(
      event: CheckpointEvent.arrival,
      serviceTypes: [ServiceType.er],
    ),
  ],
  requiredForDischarge: true,
);

void main() {
  group('keys from labels', () {
    test('snake_case of the words, unique against the taken ones', () {
      expect(checkpointKeyFromLabel('Date of injury'), 'date_of_injury');
      expect(checkpointKeyFromLabel('  Stoma — type? '), 'stoma_type');
      expect(
        checkpointKeyFromLabel('Stoma type', taken: {'stoma_type'}),
        'stoma_type_2',
      );
      expect(checkpointKeyFromLabel('!!!'), 'field');
      expect(checkpointKeyFromLabel('24h output'), 'field_24h_output');
      expect(
        checkpointKeyFromLabel(
          '2',
          fallback: 'option',
          mayStartWithDigit: true,
        ),
        '2',
      );
    });
  });

  group('CheckpointForm', () {
    test('survives a round trip through the row it is stored as', () {
      final row = {..._form.toMap(), 'version': 3};
      final restored = CheckpointForm.fromMap(row, docId: 'f1');
      expect(restored.code, 'war_injury');
      expect(restored.fields, _form.fields);
      expect(restored.triggers, _form.triggers);
      expect(restored.requiredForDischarge, isTrue);
      expect(restored.version, 3);
    });

    test('a field keeps only what its type uses', () {
      const f = CheckpointFormField(
        key: 'note',
        label: 'Note',
        type: CheckpointFieldType.text,
        unit: 'mm',
        min: 1,
        options: [CheckpointFormOption(code: 'x', label: 'X')],
        allowFuture: true,
      );
      expect(f.toMap(), {'key': 'note', 'label': 'Note', 'type': 'text'});
    });

    test('a rule keeps only the filters its event takes', () {
      const t = CheckpointTrigger(
        event: CheckpointEvent.admission,
        serviceTypes: [ServiceType.admission],
        regions: [AnatomicalRegion.abdomen],
        keywords: ['colostomy'],
      );
      expect(t.toMap(), {
        'event': 'admission',
        'service_types': ['admission'],
      });
      const op = CheckpointTrigger(
        event: CheckpointEvent.operationSigned,
        regions: [AnatomicalRegion.abdomen],
        keywords: ['colostomy'],
      );
      expect(op.toMap(), {
        'event': 'operation_signed',
        'regions': ['abdomen'],
        'keywords': ['colostomy'],
      });
      expect(CheckpointTrigger.fromMap(op.toMap()), op);
    });

    test('rules round-trip every filter', () {
      const t = CheckpointTrigger(
        event: CheckpointEvent.actionCompleted,
        serviceLineIds: ['sl-burns'],
        actionCategories: [ActionCategory.consultation],
        keywords: ['wound'],
      );
      expect(CheckpointTrigger.fromMap(t.toMap()), t);
      const p = CheckpointTrigger(
        event: CheckpointEvent.pathwayStarted,
        pathwayKinds: [ClinicalPathwayKind.stoma],
      );
      expect(CheckpointTrigger.fromMap(p.toMap()), p);
    });

    test('an unknown field type or event is dropped, not guessed', () {
      final f = CheckpointForm.fromMap({
        'code': 'x',
        'name': 'X',
        'fields': [
          {'key': 'a', 'label': 'A', 'type': 'colour'},
          {'key': 'b', 'label': 'B', 'type': 'yes_no'},
        ],
        'triggers': [
          {'event': 'lunch'},
          {'event': 'manual'},
        ],
      });
      expect(f.fields.map((x) => x.key), ['b']);
      expect(f.triggers.map((t) => t.event), [CheckpointEvent.manual]);
      expect(f.isManualOnly, isTrue);
    });

    test('schemaError says what an administrator must fix', () {
      expect(_form.schemaError(), isNull);
      expect(_form.copyWith(name: ' ').schemaError(), contains('name'));
      expect(
        _form.copyWith(fields: [_injury, _injury]).schemaError(),
        contains('share the key'),
      );
      expect(
        _form.copyWith(fields: [_stoma.copyWith(options: [])]).schemaError(),
        contains('at least one option'),
      );
      expect(
        _form
            .copyWith(
              fields: [
                const CheckpointFormField(
                  key: 'n',
                  label: 'N',
                  type: CheckpointFieldType.number,
                  min: 5,
                  max: 1,
                ),
              ],
            )
            .schemaError(),
        contains('above its highest'),
      );
      expect(
        _form.copyWith(fields: [_injury.copyWith(retired: true)]).schemaError(),
        'Add at least one field.',
      );
    });

    test('once answered, a field or option is retired, never removed', () {
      expect(
        CheckpointForm.answeredChangeError(
          _form,
          _form.copyWith(fields: [_injury]),
        ),
        contains('retire it'),
      );
      expect(
        CheckpointForm.answeredChangeError(
          _form,
          _form.copyWith(
            fields: [
              _injury.copyWith(type: CheckpointFieldType.date),
              _stoma,
            ],
          ),
        ),
        contains('type cannot change'),
      );
      expect(
        CheckpointForm.answeredChangeError(
          _form,
          _form.copyWith(
            fields: [
              _injury,
              _stoma.copyWith(options: _stoma.options.take(2).toList()),
            ],
          ),
        ),
        contains('"Double barrel"'),
      );
      // Relabelling and retiring are fine.
      expect(
        CheckpointForm.answeredChangeError(
          _form,
          _form.copyWith(
            fields: [
              _injury.copyWith(label: 'When injured', retired: true),
              _stoma.copyWith(
                options: [
                  for (final o in _stoma.options)
                    o.code == 'end' ? o.copyWith(retired: true) : o,
                ],
              ),
            ],
          ),
        ),
        isNull,
      );
    });
  });

  group('a value against its field', () {
    final now = DateTime.utc(2026, 10, 4, 12);

    test('a required field may be blank in a draft, not when signing', () {
      expect(_injury.validate(null), isNull);
      expect(_injury.validate('  '), isNull);
      expect(
        _injury.validate(null, signing: true),
        'Date of injury is required.',
      );
    });

    test('a date and time parses and is not in the future', () {
      expect(_injury.validate('2026-10-01T14:30:00Z', now: now), isNull);
      expect(
        _injury.validate('yesterday', now: now),
        contains('date and time'),
      );
      expect(
        _injury.validate('2026-10-05T12:00:00Z', now: now),
        contains('future'),
      );
      expect(
        _injury
            .copyWith(allowFuture: true)
            .validate('2026-10-05T12:00:00Z', now: now),
        isNull,
      );
    });

    test('a date is a real calendar day', () {
      const f = CheckpointFormField(
        key: 'd',
        label: 'Day',
        type: CheckpointFieldType.date,
      );
      expect(f.validate('2026-10-01', now: now), isNull);
      expect(f.validate('2026-02-30', now: now), contains('must be a date'));
      expect(
        f.validate('2026-10-05', now: now),
        isNull,
        reason: 'a day of grace',
      );
      expect(f.validate('2026-10-06', now: now), contains('future'));
    });

    test('a single choice is one live option, or a retired one it held', () {
      expect(_stoma.validate('loop'), isNull);
      expect(_stoma.validate('ileal'), contains('not an option'));
      final retiredEnd = _stoma.copyWith(
        options: [
          for (final o in _stoma.options)
            o.code == 'end' ? o.copyWith(retired: true) : o,
        ],
      );
      expect(retiredEnd.validate('end'), contains('not an option'));
      expect(retiredEnd.validate('end', prior: 'end'), isNull);
      expect(retiredEnd.liveOptions.map((o) => o.code), [
        'loop',
        'double_barrel',
      ]);
    });

    test('a multiple choice is a list of distinct codes', () {
      const f = CheckpointFormField(
        key: 'm',
        label: 'Mechanism',
        type: CheckpointFieldType.multiChoice,
        options: [
          CheckpointFormOption(code: 'blast', label: 'Blast'),
          CheckpointFormOption(code: 'gsw', label: 'Gunshot'),
        ],
      );
      expect(f.validate(['blast', 'gsw']), isNull);
      expect(f.validate(['blast', 'blast']), contains('twice'));
      expect(f.validate('blast'), contains('takes one of its options'));
      expect(f.display(['gsw', 'blast']), 'Gunshot, Blast');
    });

    test('numbers keep to their type and limits', () {
      const f = CheckpointFormField(
        key: 'w',
        label: 'Wounds',
        type: CheckpointFieldType.integer,
        min: 0,
        max: 50,
      );
      expect(f.validate(3), isNull);
      expect(f.validate(2.5), contains('whole number'));
      expect(f.validate(51), 'Wounds cannot be above 50.');
      expect(f.validate('3'), contains('must be a number'));
      const g = CheckpointFormField(
        key: 'l',
        label: 'Blood loss',
        type: CheckpointFieldType.number,
        unit: 'mL',
      );
      expect(g.display(250), '250 mL');
    });

    test('display reads an answer as a clinician would', () {
      expect(_stoma.display('double_barrel'), 'Double barrel');
      expect(_stoma.display(null), isNull);
      const yn = CheckpointFormField(
        key: 't',
        label: 'Tourniquet',
        type: CheckpointFieldType.yesNo,
      );
      expect(yn.display(false), 'No');
      expect(yn.validate('yes'), contains('yes or no'));
    });
  });

  group('the mock service holds to the database', () {
    late MockDatabaseService db;

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      await db.addEncounter(
        ClinicalService(
          id: 'e1',
          patientId: 'p1',
          type: ServiceType.er,
          timestamp: DateTime.now(),
        ),
      );
    });

    test('a draft, then a signature, then an amendment', () async {
      final formId = await db.addCheckpointForm(_form);
      final first = await db.saveCheckpointFormResponse(
        formId: formId,
        encounterId: 'e1',
        values: {'stoma_type': 'loop', 'date_of_injury': ''},
      );
      await expectLater(
        db.saveCheckpointFormResponse(
          formId: formId,
          encounterId: 'e1',
          values: {'stoma_type': 'loop'},
          sign: true,
        ),
        throwsA(isA<StateError>()),
      );
      final injured = DateTime.now()
          .subtract(const Duration(days: 2))
          .toUtc()
          .toIso8601String();
      // A save names the version it was opened on.
      Future<DateTime?> seen() async =>
          (await db.getCheckpointFormResponsesStream('e1').first)
              .single
              .updatedAt;
      await expectLater(
        db.saveCheckpointFormResponse(
          formId: formId,
          encounterId: 'e1',
          values: {'stoma_type': 'loop', 'date_of_injury': injured},
          sign: true,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Someone else saved'),
          ),
        ),
        reason: 'a save that has not seen the draft',
      );
      await db.saveCheckpointFormResponse(
        formId: formId,
        encounterId: 'e1',
        values: {'stoma_type': 'loop', 'date_of_injury': injured},
        sign: true,
        basedOn: await seen(),
      );
      await expectLater(
        db.saveCheckpointFormResponse(
          formId: formId,
          encounterId: 'e1',
          values: {'stoma_type': 'end', 'date_of_injury': injured},
          basedOn: await seen(),
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('amended'),
          ),
        ),
      );
      await expectLater(
        db.saveCheckpointFormResponse(
          formId: formId,
          encounterId: 'e1',
          values: {'stoma_type': 'end', 'date_of_injury': injured},
          sign: true,
          basedOn: await seen(),
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Say why'),
          ),
        ),
      );
      final again = await db.saveCheckpointFormResponse(
        formId: formId,
        encounterId: 'e1',
        values: {'stoma_type': 'end', 'date_of_injury': injured},
        sign: true,
        basedOn: await seen(),
        reason: 'Stoma was an end colostomy',
      );
      expect(again, first, reason: 'one response per form and encounter');
      final responses = await db.getCheckpointFormResponsesStream('e1').first;
      expect(responses, hasLength(1));
      final r = responses.single;
      expect(r.isSigned, isTrue);
      expect(r.isAmended, isTrue);
      expect(r.reason, 'Stoma was an end colostomy');
      expect(r.values['stoma_type'], 'end');
      expect(r.history.single.values['stoma_type'], 'loop');
      expect(r.history.single.replacedReason, 'Stoma was an end colostomy');
      expect(r.history.single.snapshotName, 'War injury details');
      expect(r.patientId, 'p1');
      expect(r.snapshotName, 'War injury details');

      // Signed again with nothing changed: nothing recorded.
      await db.saveCheckpointFormResponse(
        formId: formId,
        encounterId: 'e1',
        values: {'stoma_type': 'end', 'date_of_injury': injured},
        sign: true,
        basedOn: await seen(),
        reason: 'Signed again',
      );
      expect(
        (await db.getCheckpointFormResponsesStream('e1').first)
            .single
            .history,
        hasLength(1),
      );
    });

    test('an answered form retires instead of removing', () async {
      final formId = await db.addCheckpointForm(_form);
      final added = (await db.getCheckpointFormsStream().first).single;
      expect(added.id, formId);
      expect(await db.checkpointFormHasResponses(formId), isFalse);
      await db.saveCheckpointFormResponse(
        formId: formId,
        encounterId: 'e1',
        values: {'stoma_type': 'loop'},
      );
      expect(await db.checkpointFormHasResponses(formId), isTrue);
      await expectLater(
        db.updateCheckpointForm(added.copyWith(fields: [_injury])),
        throwsA(isA<StateError>()),
      );
      await db.updateCheckpointForm(
        added.copyWith(fields: [_injury, _stoma.copyWith(retired: true)]),
      );
      final updated = (await db.getCheckpointFormsStream().first).single;
      expect(updated.version, 2);
      // A retired field keeps the answer it had, whatever is sent.
      final before = (await db.getCheckpointFormResponsesStream('e1').first)
          .single;
      await db.saveCheckpointFormResponse(
        formId: formId,
        encounterId: 'e1',
        values: {'stoma_type': 'end'},
        basedOn: before.updatedAt,
      );
      expect(
        (await db.getCheckpointFormResponsesStream('e1').first)
            .single
            .values['stoma_type'],
        'loop',
        reason: 'a retired field takes no new answer',
      );
    });

    test('a code is unique', () async {
      await db.addCheckpointForm(_form);
      await expectLater(
        db.addCheckpointForm(_form.copyWith(id: '')),
        throwsA(isA<StateError>()),
      );
    });
  });
}
