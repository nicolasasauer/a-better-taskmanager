import '../rust/api/file_locks.dart' as rust;
import '../rust/api/file_locks.dart' show FileLockResult;

export '../rust/api/file_locks.dart'
    show FileLockResult, FileUseKind, FileUserInfo;

/// Finds the processes that use a file or folder. An interface so the UI
/// can be tested without real files.
abstract interface class FileLockSource {
  Future<FileLockResult> find(String path);
}

/// The real implementation, backed by the Rust core.
class RustFileLockSource implements FileLockSource {
  const RustFileLockSource();

  @override
  Future<FileLockResult> find(String path) => rust.findFileUsers(path: path);
}
