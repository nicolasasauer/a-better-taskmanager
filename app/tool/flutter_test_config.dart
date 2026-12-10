// The screenshots show the overview's status line, which the Rust core
// decides: load it as the tests do (`cargo build -p tm_bridge` first).

import 'dart:async';

import '../test/flutter_test_config.dart' as tests;

Future<void> testExecutable(FutureOr<void> Function() testMain) =>
    tests.testExecutable(testMain);
