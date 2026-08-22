import 'dart:async';
import 'dart:isolate';
import 'package:flutter/foundation.dart';

/// Executes a computation off the UI thread using [Isolate.run] on native platforms.
/// On Flutter Web ([kIsWeb]), where `dart:isolate` is not supported, it runs
/// the computation directly on the main thread to prevent runtime errors.
Future<R> runOffThread<R>(R Function() computation) async {
  if (kIsWeb) {
    return computation();
  }
  return Isolate.run(computation);
}
