import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/draft_persistence.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/form_draft.dart';

/// The in-memory store already carries a draft across leaving a chart. What it
/// could not survive was the process going away — a browser refresh, a crash,
/// a tablet going flat mid-observation — which in a field hospital is the
/// likelier way to lose what was typed. These hold that seam.
void main() {
  late InMemoryDraftPersistence disk;

  setUp(() => disk = InMemoryDraftPersistence());

  FormDraftStore openChart(String patientId) =>
      FormDraftStore(scope: patientId, persistence: disk);

  group('surviving the process', () {
    test('typed text comes back after the app is restarted', () {
      final typing = TextEditingController();
      openChart('p1').form('note:e1').bindText('content', typing);
      typing.text = 'Ward round, wound clean';
      typing.dispose();

      // The app dies here. A new run builds a new store over the same disk.
      final reopened = TextEditingController();
      addTearDown(reopened.dispose);
      openChart('p1').form('note:e1').bindText('content', reopened);

      expect(reopened.text, 'Ward round, wound clean');
    });

    test('a restored draft still loses to a record loaded from the server', () {
      final typing = TextEditingController();
      openChart('p1').form('vitals:e1').bindText('hr', typing);
      typing.text = '96';
      typing.dispose();

      // _loadVitalToForm populates from the record before binding.
      final loaded = TextEditingController(text: '80');
      addTearDown(loaded.dispose);
      openChart('p1').form('vitals:e1').bindText('hr', loaded);

      expect(loaded.text, '80', reason: 'the record is authoritative');
    });

    test('a restored chart reports its unsaved work immediately', () {
      final typing = TextEditingController();
      openChart('p1').form('note:e1').bindText('content', typing);
      typing.text = 'half a sentence';
      typing.dispose();

      final reopened = openChart('p1');

      expect(reopened.hasUnsavedDrafts.value, isTrue,
          reason: 'the tab must show its marker before any form is built');
      expect(reopened.pendingForms, ['note:e1']);
    });

    test('one patient cannot see another patient draft', () {
      final typing = TextEditingController();
      openChart('p1').form('note:e1').bindText('content', typing);
      typing.text = 'about patient one';
      typing.dispose();

      final other = TextEditingController();
      addTearDown(other.dispose);
      openChart('p2').form('note:e1').bindText('content', other);

      expect(other.text, isEmpty);
    });
  });

  group('saving and discarding reach the disk', () {
    test('discarding after a save does not leave the draft behind', () {
      final typing = TextEditingController();
      final draft = openChart('p1').form('note:e1');
      draft.bindText('content', typing);
      typing.text = 'saved and done';
      draft.discard();
      typing.dispose();

      final reopened = TextEditingController();
      addTearDown(reopened.dispose);
      openChart('p1').form('note:e1').bindText('content', reopened);

      expect(reopened.text, isEmpty);
    });

    test('clearing the field clears it on disk too', () {
      final typing = TextEditingController();
      addTearDown(typing.dispose);
      openChart('p1').form('note:e1').bindText('content', typing);
      typing.text = 'typed';
      typing.text = '';

      expect(disk.read('p1'), isEmpty);
    });

    test('closing the chart for good drops the patient scope', () {
      final typing = TextEditingController();
      addTearDown(typing.dispose);
      final store = openChart('p1');
      store.form('note:e1').bindText('content', typing);
      typing.text = 'transient';

      store.discardAll();

      expect(disk.read('p1'), isEmpty);
    });
  });

  group('what is allowed onto the disk', () {
    test('JSON-safe values round-trip', () {
      openChart('p1').form('note:e1').setValue('category', 'progress');

      expect(
        openChart('p1').form('note:e1').value<String>('category'),
        'progress',
      );
    });

    test('a value JSON cannot carry stays in memory rather than crashing', () {
      // clinical_plan_form's draft holds DateTimes, Sets and staged actions.
      final store = openChart('p1');
      store.form('plan:e1').setValue('state', {
        'text.summary': 'kept',
        'scheduledFor': DateTime(2026, 9, 22),
      });

      // Still readable in this run, exactly as before persistence existed.
      final live = store.form('plan:e1').value<Map<String, Object?>>('state');
      expect(live?['scheduledFor'], isA<DateTime>());

      // But it does not come back, and nothing threw getting here.
      expect(disk.read('p1'), isEmpty,
          reason: 'a half-written map would restore worse than nothing');
    });
  });

  group('a shared device', () {
    test('signing out leaves nothing for the next clinician', () async {
      final typing = TextEditingController();
      addTearDown(typing.dispose);
      openChart('p1').form('note:e1').bindText('content', typing);
      typing.text = 'about a named patient';

      await disk.clearAll();

      expect(disk.read('p1'), isEmpty);
      final next = TextEditingController();
      addTearDown(next.dispose);
      openChart('p1').form('note:e1').bindText('content', next);
      expect(next.text, isEmpty);
    });
  });

  test('a store with no scope keeps its old memory-only behaviour', () {
    final typing = TextEditingController();
    final store = FormDraftStore(persistence: disk);
    store.form('note:e1').bindText('content', typing);
    typing.text = 'transient';
    typing.dispose();

    expect(disk.store, isEmpty, reason: 'nothing to key a scope by');

    final rebuilt = TextEditingController();
    addTearDown(rebuilt.dispose);
    FormDraftStore(persistence: disk)
        .form('note:e1')
        .bindText('content', rebuilt);
    expect(rebuilt.text, isEmpty);
  });
}
