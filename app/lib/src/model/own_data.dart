import 'dart:io';

import 'package:flutter/foundation.dart';

/// What Glasstask keeps in its data folder, by kind, in bytes.
@immutable
class OwnDataSizes {
  const OwnDataSizes({
    required this.history,
    required this.storageHistory,
    required this.other,
  });

  /// The usage history (CPU, memory, processes, events).
  final int history;

  /// Fill levels of the drives, stored analyses and noticed files.
  final int storageHistory;

  /// Settings and everything else.
  final int other;

  int get total => history + storageHistory + other;
}

/// Adds up the files in [directory] (with its subfolders) by kind; all zero
/// if it doesn't exist.
Future<OwnDataSizes> ownDataSizes(String directory) async {
  var history = 0, storage = 0, other = 0;
  final dir = Directory(directory);
  if (await dir.exists()) {
    await for (final e in dir.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final int size;
      try {
        size = await e.length();
      } on FileSystemException {
        continue; // gone or locked meanwhile
      }
      final name = e.uri.pathSegments.last;
      if (name.startsWith('history.sqlite3')) {
        history += size;
      } else if (name.startsWith('storage.sqlite3')) {
        storage += size;
      } else {
        other += size;
      }
    }
  }
  return OwnDataSizes(history: history, storageHistory: storage, other: other);
}
