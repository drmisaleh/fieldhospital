import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/smart_tools/smart_phrase.dart';
import 'package:icrc_fieldhospital/data/models/vital_entry.dart';
import 'package:icrc_fieldhospital/data/services/smart_tools/smart_link_resolver.dart';
import 'package:icrc_fieldhospital/data/services/smart_tools/smart_list_parser.dart';
import 'package:icrc_fieldhospital/data/services/smart_tools/smart_tools_guard.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_text_editing_controller.dart';

void main() {
  group('SmartPhrase & SmartPhraseCatalog', () {
    test('triggers and serialization work as expected', () {
      final phrase = SmartPhrase(
        id: 'p1',
        code: 'custom',
        title: 'Custom Note',
        content: 'Patient examined at @TIME@. Findings: {normal|abnormal}',
      );

      expect(phrase.trigger, '.custom');
      final map = phrase.toMap();
      final fromMap = SmartPhrase.fromMap(map);
      expect(fromMap.id, 'p1');
      expect(fromMap.code, 'custom');
      expect(fromMap.title, 'Custom Note');
      expect(fromMap.content, phrase.content);
      expect(fromMap.isSystem, isTrue);
    });

    test('catalog contains standard emergency and field hospital phrases', () {
      expect(SmartPhraseCatalog.defaults.length, greaterThanOrEqualTo(5));

      final soap = SmartPhraseCatalog.find('.soap');
      expect(soap, isNotNull);
      expect(soap!.code, 'soap');
      expect(soap.content, contains('SUBJECTIVE:'));
      expect(soap.content, contains('PLAN:'));

      final vitals = SmartPhraseCatalog.find('vitals');
      expect(vitals, isNotNull);
      expect(vitals!.code, 'vitals');

      final trauma = SmartPhraseCatalog.find('.trauma');
      expect(trauma, isNotNull);
      expect(trauma!.category, 'Trauma & Emergency');

      final nonexistent = SmartPhraseCatalog.find('.unknown_phrase');
      expect(nonexistent, isNull);
    });
  });

  group('SmartLinkResolver', () {
    final testDob = DateTime(1990, 5, 15);
    final patient = Patient(
      id: 'pt-100',
      name: 'Amira Hassan',
      dateOfBirth: testDob,
      nationalId: 'NAT-1234',
      gender: Gender.female,
      phoneNumbers: const ['+970599000000'],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
      bloodGroup: 'O+',
      allergies: 'Penicillin, Sulfa',
    );

    final vitals = VitalEntry(
      id: 'v-1',
      patientId: 'pt-100',
      encounterId: 'enc-1',
      timestamp: DateTime(2026, 9, 23, 10, 30),
      bloodPressure: '125/82',
      heartRate: 78,
      respiratoryRate: 18,
      spo2: 99,
      temperature: 36.8,
      painLevel: 2,
    );

    test('interpolates complete patient and vitals context', () {
      final context = SmartLinkContext(
        patient: patient,
        latestVitals: vitals,
        triageCategory: 'Yellow (Delayed)',
        chiefComplaint: 'Right leg pain post blast',
        clinicianName: 'Dr. Sarah Smith',
        now: DateTime(2026, 9, 23, 14, 45),
      );

      const template =
          'Patient @NAME@ (@AGE@ @GENDER@) with blood group @BLOOD_GROUP@. Allergies: @ALLERGIES@. '
          'Triage: @TRIAGE@. Chief Complaint: @CHIEF_COMPLAINT@. '
          'Vitals: @BP@, HR: @HR@, RR: @RR@, SpO2: @SPO2@, Temp: @TEMP@. Summary: @VITALS@. '
          'Date: @DATE@ @TIME@ by @CLINICIAN@.';

      final resolved = SmartLinkResolver.resolve(template, context);

      expect(resolved, contains('Patient Amira Hassan'));
      expect(resolved, contains('Female'));
      expect(resolved, contains('blood group O+'));
      expect(resolved, contains('Allergies: Penicillin, Sulfa'));
      expect(resolved, contains('Triage: Yellow (Delayed)'));
      expect(resolved, contains('Chief Complaint: Right leg pain post blast'));
      expect(resolved, contains('125/82'));
      expect(resolved, contains('HR: 78 bpm'));
      expect(resolved, contains('RR: 18/min'));
      expect(resolved, contains('SpO2: 99%'));
      expect(resolved, contains('Temp: 36.8°C'));
      expect(resolved, contains('Date: 2026-09-23 14:45 by Dr. Sarah Smith'));
    });

    test('handles missing or unidentified patient safely', () {
      final unidentified = Patient(
        id: 'pt-999',
        name: '',
        dateOfBirth: DateTime(2000, 1, 1),
        nationalId: '',
        gender: Gender.male,
        phoneNumbers: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        isUnidentified: true,
        unidentifiedLabel: 'Casualty Red-04',
      );

      final context = SmartLinkContext(patient: unidentified);
      final resolved = SmartLinkResolver.resolve(
        'Casualty: @NAME@. Allergies: @ALLERGIES@. Meds: @MEDS@. Vitals: @VITALS@.',
        context,
      );

      expect(resolved, contains('Casualty: Casualty Red-04'));
      // Nothing on the record is unknown, never NKDA.
      expect(resolved, contains('Allergies: Allergy status not recorded'));
      expect(resolved, isNot(contains('NKDA')));
      expect(resolved, contains('Meds: No active medications'));
      expect(resolved, contains('Vitals: No vitals recorded'));
    });

    test('leaves unknown tokens untouched', () {
      const template = 'Report: @UNKNOWN_CUSTOM_FIELD@ for @NAME@.';
      final resolved = SmartLinkResolver.resolve(
        template,
        SmartLinkContext(patient: patient),
      );
      expect(resolved, contains('@UNKNOWN_CUSTOM_FIELD@'));
      expect(resolved, contains('for Amira Hassan'));
    });
  });

  group('SmartListParser', () {
    const sample =
        'Abdomen is {soft|rigid|distended}. Pain is {mild|moderate|severe}. Extremities {warm|cool}.';

    test('findAll finds all picklists and extracts options', () {
      final matches = SmartListParser.findAll(sample);
      expect(matches.length, 3);

      expect(matches[0].raw, '{soft|rigid|distended}');
      expect(matches[0].options, ['soft', 'rigid', 'distended']);

      expect(matches[1].raw, '{mild|moderate|severe}');
      expect(matches[1].options, ['mild', 'moderate', 'severe']);

      expect(matches[2].raw, '{warm|cool}');
      expect(matches[2].options, ['warm', 'cool']);
    });

    test('hasUnresolved checks correctly', () {
      expect(SmartListParser.hasUnresolved(sample), isTrue);
      expect(
        SmartListParser.hasUnresolved('Normal abdomen. No pain.'),
        isFalse,
      );
    });

    test('findNext navigates forward and wraps around', () {
      // Starting before first match
      final first = SmartListParser.findNext(sample, 0);
      expect(first, isNotNull);
      expect(first!.raw, '{soft|rigid|distended}');

      // Starting between first and second match (e.g. after index 25)
      final second = SmartListParser.findNext(sample, 30);
      expect(second, isNotNull);
      expect(second!.raw, '{mild|moderate|severe}');

      // Starting past all matches wraps around to first
      final wrapped = SmartListParser.findNext(sample, 200);
      expect(wrapped, isNotNull);
      expect(wrapped!.raw, '{soft|rigid|distended}');

      // Negative offset treated as 0
      final neg = SmartListParser.findNext(sample, -5);
      expect(neg?.raw, '{soft|rigid|distended}');
    });

    test('replaceMatch replaces specific target without affecting others', () {
      final matches = SmartListParser.findAll(sample);
      final replaced = SmartListParser.replaceMatch(sample, matches[1], 'mild');

      expect(
        replaced,
        'Abdomen is {soft|rigid|distended}. Pain is mild. Extremities {warm|cool}.',
      );
      expect(SmartListParser.findAll(replaced).length, 2);
    });

    test('supports nested { } with depth-aware option splitting', () {
      const nestedSample =
          'Abdomen is {soft|tender: {mild|moderate|severe}|rigid}. Pupils {equal|unequal: {left larger|right larger}}.';

      final matches = SmartListParser.findAll(nestedSample);
      expect(matches.length, 2);

      // First match has nested options
      expect(matches[0].raw, '{soft|tender: {mild|moderate|severe}|rigid}');
      expect(matches[0].hasNested, isTrue);
      expect(matches[0].options, [
        'soft',
        'tender: {mild|moderate|severe}',
        'rigid',
      ]);

      // Second match has nested options
      expect(matches[1].raw, '{equal|unequal: {left larger|right larger}}');
      expect(matches[1].hasNested, isTrue);
      expect(matches[1].options, ['equal', 'unequal: {left larger|right larger}']);
    });

    test('progressive cascading expansion works cleanly', () {
      const text = 'Findings: {normal|abnormal: {mild|severe}}.';

      // Step 1: Clinician chooses "abnormal: {mild|severe}"
      final firstMatch = SmartListParser.findFirst(text);
      expect(firstMatch, isNotNull);
      expect(firstMatch!.hasNested, isTrue);

      final step1 = SmartListParser.replaceMatch(
        text,
        firstMatch,
        firstMatch.options[1],
      );
      expect(step1, 'Findings: abnormal: {mild|severe}.');

      // Step 2: The remaining child SmartList is immediately active for the next F2 step
      final secondMatch = SmartListParser.findFirst(step1);
      expect(secondMatch, isNotNull);
      expect(secondMatch!.raw, '{mild|severe}');
      expect(secondMatch.hasNested, isFalse);
      expect(secondMatch.options, ['mild', 'severe']);

      final step2 = SmartListParser.replaceMatch(
        step1,
        secondMatch,
        secondMatch.options[0],
      );
      expect(step2, 'Findings: abnormal: mild.');
      expect(SmartListParser.hasUnresolved(step2), isFalse);
    });

    test('supports multi-select SmartLists with natural English joining', () {
      const multiSample = 'Symptoms include {;fever|cough|chills|nausea}.';
      final match = SmartListParser.findFirst(multiSample);

      expect(match, isNotNull);
      expect(match!.isMultiSelect, isTrue);
      expect(match.options, ['fever', 'cough', 'chills', 'nausea']);

      // 1 item
      expect(SmartListParser.joinOptions(['fever']), 'fever');

      // 2 items
      expect(SmartListParser.joinOptions(['fever', 'cough']), 'fever and cough');

      // 3 items (Oxford comma)
      expect(
        SmartListParser.joinOptions(['fever', 'cough', 'chills']),
        'fever, cough, and chills',
      );

      // Replaces multi-select cleanly
      final replaced = SmartListParser.replaceMatch(
        multiSample,
        match,
        SmartListParser.joinOptions(['fever', 'cough']),
      );
      expect(replaced, 'Symptoms include fever and cough.');
    });

    test('supports defaults and resolveAllDefaults shortcut', () {
      const doc =
          'Abdomen {*Soft|Tender|Rigid}. Pupils {default:Equal|Unequal}. Lungs {*Clear|Wheezes}. Pain {None|Mild}.';

      final matches = SmartListParser.findAll(doc);
      expect(matches.length, 4);

      // Starred default
      expect(matches[0].hasDefault, isTrue);
      expect(matches[0].defaultOption, 'Soft');
      expect(matches[0].options, ['Soft', 'Tender', 'Rigid']);

      // default: prefix
      expect(matches[1].hasDefault, isTrue);
      expect(matches[1].defaultOption, 'Equal');
      expect(matches[1].options, ['Equal', 'Unequal']);

      // Third has default
      expect(matches[2].hasDefault, isTrue);
      expect(matches[2].defaultOption, 'Clear');

      // Fourth has no default
      expect(matches[3].hasDefault, isFalse);
      expect(matches[3].defaultOption, isNull);

      // Accept All Defaults resolves all 3 with defaults, leaving the 4th untouched
      final resolved = SmartListParser.resolveAllDefaults(doc);
      expect(
        resolved,
        'Abdomen Soft. Pupils Equal. Lungs Clear. Pain {None|Mild}.',
      );
      expect(SmartListParser.findAll(resolved).length, 1);
    });
  });

  group('SmartToolsGuard', () {
    test('detects unresolved sections and builds readable blocking reason', () {
      final sections = {
        'hpi': 'Patient reports {mild|severe} burn injury.',
        'exam': 'Abdomen {soft|tender}. Lungs clear.',
        'plan': 'Wound dressing applied. Follow-up in 2 days.',
      };

      expect(SmartToolsGuard.hasUnresolved(sections), isTrue);

      final unresolved = SmartToolsGuard.unresolvedBySection(sections);
      expect(unresolved['hpi'], 1);
      expect(unresolved['exam'], 1);
      expect(unresolved.containsKey('plan'), isFalse);

      final blocking = SmartToolsGuard.blockingReason(sections);
      expect(blocking, isNotNull);
      expect(blocking, contains('hpi, exam'));

      // Single section test
      final single = {'hpi': 'Patient reports {mild|severe} pain.'};
      final singleBlocking = SmartToolsGuard.blockingReason(single);
      expect(
        singleBlocking,
        contains('The hpi section contains 1 unselected template choice'),
      );

      // Clean notes have null blocking reason
      final clean = {'hpi': 'Pain resolved.', 'plan': 'Discharged.'};
      expect(SmartToolsGuard.blockingReason(clean), isNull);
    });
  });

  group('SmartTextEditingController', () {
    testWidgets('renders highlighted TextSpans for SmartLists', (tester) async {
      final controller = SmartTextEditingController(
        text: 'Exam: {normal|abnormal} findings.',
      );

      late TextSpan span;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              span = controller.buildTextSpan(
                context: context,
                withComposing: false,
              );
              return const SizedBox();
            },
          ),
        ),
      );

      expect(span.children, isNotNull);
      expect(span.children!.length, 3);
      expect((span.children![0] as TextSpan).text, 'Exam: ');
      expect((span.children![1] as TextSpan).text, '{normal|abnormal}');
      expect((span.children![1] as TextSpan).style?.backgroundColor, isNotNull);
      expect((span.children![2] as TextSpan).text, ' findings.');
    });

    test('detects active dot trigger at cursor correctly', () {
      final controller = SmartTextEditingController();

      // Start of line typing .so
      controller.text = '.so';
      controller.selection = const TextSelection.collapsed(offset: 3);
      final trigger = controller.getActiveDotTrigger();
      expect(trigger, isNotNull);
      expect(trigger!.query, 'so');
      expect(trigger.start, 0);
      expect(trigger.end, 3);

      // Typing after a space: "History: .vitals"
      controller.text = 'History: .vitals';
      controller.selection = const TextSelection.collapsed(offset: 16);
      final vitalsTrigger = controller.getActiveDotTrigger();
      expect(vitalsTrigger, isNotNull);
      expect(vitalsTrigger!.query, 'vitals');
      expect(vitalsTrigger.start, 9);

      // Decimal point: "Give 12.5 mg" -> should NOT trigger
      controller.text = 'Give 12.5 mg';
      controller.selection = const TextSelection.collapsed(offset: 9);
      expect(controller.getActiveDotTrigger(), isNull);

      // Dot in email / word: "test.email" -> should NOT trigger
      controller.text = 'test.email';
      controller.selection = const TextSelection.collapsed(offset: 10);
      expect(controller.getActiveDotTrigger(), isNull);
    });

    test('getActiveTrigger finds an @token being typed, and not an email', () {
      final controller = SmartTextEditingController();

      controller.text = 'Seen by @cl';
      controller.selection = const TextSelection.collapsed(offset: 11);
      final trigger = controller.getActiveTrigger();
      expect(trigger, isNotNull);
      expect(trigger!.isToken, isTrue);
      expect(trigger.query, 'cl');
      expect(trigger.start, 8);
      // A token is not a phrase.
      expect(controller.getActiveDotTrigger(), isNull);

      // An address is not a trigger: the @ follows a letter.
      controller.text = 'Contact a@b';
      controller.selection = const TextSelection.collapsed(offset: 11);
      expect(controller.getActiveTrigger(), isNull);

      // A token typed in full is finished, not still being searched for.
      controller.text = '@NAME@';
      controller.selection = const TextSelection.collapsed(offset: 6);
      expect(controller.getActiveTrigger(), isNull);

      // Whichever sigil is nearer the cursor is the one being typed.
      controller.text = '.soap @na';
      controller.selection = const TextSelection.collapsed(offset: 9);
      expect(controller.getActiveTrigger()!.sigil, '@');
      controller.text = '@NAME@ .so';
      controller.selection = const TextSelection.collapsed(offset: 10);
      expect(controller.getActiveTrigger()!.sigil, '.');
    });

    test('getActiveTrigger finds a heading line being typed', () {
      final controller = SmartTextEditingController();

      controller.text = 'Seen.\n## Ass';
      controller.selection = const TextSelection.collapsed(offset: 12);
      final trigger = controller.getActiveTrigger();
      expect(trigger, isNotNull);
      expect(trigger!.isHeading, isTrue);
      expect(trigger.level, 2);
      expect(trigger.query, 'ass');
      expect(trigger.start, 6);
      expect(trigger.typed, '## ass');

      // Just the marks, nothing typed yet: every section is on offer.
      controller.text = '## ';
      controller.selection = const TextSelection.collapsed(offset: 3);
      expect(controller.getActiveTrigger()!.query, '');
      expect(controller.getActiveTrigger()!.level, 2);

      // Sections are level two; other headings are just headings.
      controller.text = '### Sub';
      controller.selection = const TextSelection.collapsed(offset: 7);
      expect(controller.getActiveTrigger(), isNull);

      // A rib is not a heading: no space after the #.
      controller.text = '#3 rib fracture';
      controller.selection = const TextSelection.collapsed(offset: 15);
      expect(controller.getActiveTrigger(), isNull);

      // A phrase typed on a heading line is the phrase, being nearer.
      controller.text = '## Plan .so';
      controller.selection = const TextSelection.collapsed(offset: 11);
      expect(controller.getActiveTrigger()!.isPhrase, isTrue);
    });

    test('expandTrigger replaces trigger and auto-selects first SmartList', () {
      final controller = SmartTextEditingController(text: 'Initial: .so');
      controller.selection = const TextSelection.collapsed(offset: 12);

      final trigger = controller.getActiveDotTrigger()!;
      controller.expandTrigger(
        trigger,
        'SOAP: Patient has {acute|chronic} symptoms.',
      );

      expect(
        controller.text,
        'Initial: SOAP: Patient has {acute|chronic} symptoms.',
      );
      // Selected text should be the placeholder "{acute|chronic}"
      final selectedText = controller.text.substring(
        controller.selection.baseOffset,
        controller.selection.extentOffset,
      );
      expect(selectedText, '{acute|chronic}');
    });

    test('replaceSmartList updates text and advances cursor', () {
      final controller = SmartTextEditingController(
        text: 'Pain is {mild|severe} today.',
      );
      final match = SmartListParser.findAll(controller.text).first;

      controller.replaceSmartList(match, 'mild');
      expect(controller.text, 'Pain is mild today.');
      expect(controller.selection.baseOffset, 12); // right after "mild"
    });
  });
}
