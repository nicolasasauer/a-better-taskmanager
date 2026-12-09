import 'dart:io';

/// This app's own program file name, as process lists show it.
final String ownProgramName = Platform.resolvedExecutable
    .split(RegExp(r'[/\\]'))
    .last;

/// Whether the process [name] (and, if known, [processId]) is this app
/// itself, so lists can say so: it reads and writes its own history, which
/// can put it among the busy processes.
bool isOwnProcess(String name, {int? processId}) {
  if (processId != null && processId == pid) return true;
  if (name == ownProgramName) return true;
  // Linux reports at most 15 characters of a program's name.
  return name.length == 15 && ownProgramName.startsWith(name);
}
