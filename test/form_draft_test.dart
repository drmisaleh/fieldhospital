import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/form_draft.dart';

/// Charts are not kept mounted, so leaving one disposes its form widgets.
/// These drafts are what survives that — the clinical case being a nurse
/// called away mid-observation who comes back to the numbers already typed.
/// See docs/patient-tabs-design.md §3.8.
void main() {
  late FormDraftStore store;

  setUp(() => store = FormDraftStore());

  test('typed text survives the controller being disposed', () {
    final typing = TextEditingController();
    store.form('vitals:e1').bindText('hr', typing);
    typing.text = '96';
    typing.dispose();

    // The form is rebuilt later with a fresh controller.
    final rebuilt = TextEditingController();
    addTearDown(rebuilt.dispose);
    store.form('vitals:e1').bindText('hr', rebuilt);

    expect(rebuilt.text, '96');
  });

  test('a saved record wins over a stale draft', () {
    final first = TextEditingController();
    store.form('vitals:e1').bindText('hr', first);
    first.text = '96';
    first.dispose();

    // _loadVitalToForm populates from the record before binding.
    final loaded = TextEditingController(text: '80');
    addTearDown(loaded.dispose);
    store.form('vitals:e1').bindText('hr', loaded);

    expect(loaded.text, '80', reason: 'the record is authoritative');
  });

  test('drafts are per form instance, not per form type', () {
    final one = TextEditingController();
    final two = TextEditingController();
    addTearDown(one.dispose);
    addTearDown(two.dispose);
    store.form('vitals:e1').bindText('hr', one);
    store.form('vitals:e2').bindText('hr', two);

    one.text = '96';

    expect(two.text, isEmpty, reason: 'two encounters must not share a draft');
  });

  group('unsaved-work reporting', () {
    test('starts clean, reports on input, clears when emptied', () {
      final typing = TextEditingController();
      addTearDown(typing.dispose);
      store.form('vitals:e1').bindText('hr', typing);
      expect(store.hasUnsavedDrafts.value, isFalse);

      typing.text = '96';
      expect(store.hasUnsavedDrafts.value, isTrue);

      typing.text = '';
      expect(store.hasUnsavedDrafts.value, isFalse,
          reason: 'clearing the field clears the unsaved marker');
    });

    test('whitespace alone is not unsaved work', () {
      final typing = TextEditingController();
      addTearDown(typing.dispose);
      store.form('vitals:e1').bindText('hr', typing);

      typing.text = '   ';

      expect(store.hasUnsavedDrafts.value, isFalse);
    });

    test('discarding after a save clears the marker', () {
      final typing = TextEditingController();
      addTearDown(typing.dispose);
      final draft = store.form('vitals:e1');
      draft.bindText('hr', typing);
      typing.text = '96';

      draft.discard();

      expect(store.hasUnsavedDrafts.value, isFalse);
      expect(draft.isEmpty, isTrue);
    });

    test('one form saving leaves another form unsaved work intact', () {
      final a = TextEditingController();
      final b = TextEditingController();
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      store.form('vitals:e1').bindText('hr', a);
      store.form('anthro:e1').bindText('weight', b);
      a.text = '96';
      b.text = '61';

      store.discard('vitals:e1');

      expect(store.hasUnsavedDrafts.value, isTrue);
      expect(store.pendingForms, ['anthro:e1']);
    });

    test('closing the chart drops everything', () {
      final typing = TextEditingController();
      addTearDown(typing.dispose);
      store.form('vitals:e1').bindText('hr', typing);
      typing.text = '96';

      store.discardAll();

      expect(store.hasUnsavedDrafts.value, isFalse);
      expect(store.pendingForms, isEmpty);
    });
  });

  test('non-text state round-trips', () {
    final draft = store.form('vitals:e1');
    draft.setValue('consciousLevel', 'alert');

    expect(store.form('vitals:e1').value<String>('consciousLevel'), 'alert');
    expect(store.form('vitals:e1').value<int>('consciousLevel'), isNull,
        reason: 'a wrong-typed read returns null rather than throwing');
  });
}
