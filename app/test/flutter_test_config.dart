// Runs before every test file in test/: loads the Rust core, so the logic
// that lives there (e.g. the overview's status line) is tested for real.
//
// Build it first, from the repository root: `cargo build -p tm_bridge`.

import 'dart:async';
import 'dart:io';

import 'package:a_better_taskmanager/src/rust/frb_generated.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  await loadRustCore();
  await testMain();
}

/// Loads the debug build of the Rust core from `target/debug`.
Future<void> loadRustCore() async {
  if (RustLib.instance.initialized) return;
  final file = Platform.isWindows
      ? 'tm_bridge.dll'
      : Platform.isMacOS
      ? 'libtm_bridge.dylib'
      : 'libtm_bridge.so';
  final path = '../target/debug/$file';
  if (!File(path).existsSync()) {
    throw StateError(
      'The Rust core is not built: run `cargo build -p tm_bridge` in the '
      'repository root first ($path not found).',
    );
  }
  await RustLib.init(externalLibrary: ExternalLibrary.open(path));
}
