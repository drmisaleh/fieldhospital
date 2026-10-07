import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/draft_persistence.dart';

/// Every test starts with an empty draft disk.
///
/// The app's [DraftPersistence] is a static that outlives a test, and in a
/// test it keeps what was written in memory. Now that the plan form's draft
/// reaches it (it is JSON), one test's staged orders would come back in the
/// next test's form for the same patient and encounter. A test that wants a
/// particular disk sets its own in its own setUp, which runs after this one.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  setUp(() => DraftPersistence.instance = InMemoryDraftPersistence());
  await testMain();
}
