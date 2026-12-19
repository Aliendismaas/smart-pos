import 'dart:async';

import 'package:billing_app/features/subscription/access_gate.dart';

/// Runs before every test file. Most tests use the app without an online
/// account; the "account required" rule is tested in subscription_test.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  AccessGate.requireAccount = false;
  await testMain();
}
