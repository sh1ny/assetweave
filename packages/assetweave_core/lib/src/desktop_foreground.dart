import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

typedef ForegroundIdentity = ({int process, int created});

abstract interface class DesktopForeground {
  ForegroundIdentity? current();
  void grantIfLive(ForegroundIdentity identity);
}

final class WindowsDesktopForeground implements DesktopForeground {
  const WindowsDesktopForeground({this.grant = _allow});

  final void Function(int) grant;

  @override
  ForegroundIdentity? current() {
    final created = _creationTime(GetCurrentProcess());
    return created == null ? null : (process: pid, created: created);
  }

  @override
  void grantIfLive(ForegroundIdentity identity) {
    final process = identity.process;
    if (process <= 0 || process >= 0xffffffff) return;
    final handle = OpenProcess(
      PROCESS_ACCESS_RIGHTS(PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE),
      false,
      process,
    ).value;
    if (!handle.isValid) return;
    try {
      if (WaitForSingleObject(handle, 0).value == WAIT_TIMEOUT &&
          _creationTime(handle) == identity.created) {
        grant(process);
      }
    } finally {
      handle.close();
    }
  }
}

void _allow(int process) {
  AllowSetForegroundWindow(process);
}

int? _creationTime(HANDLE handle) => using((arena) {
  final times = arena<FILETIME>(4);
  final result = GetProcessTimes(
    handle,
    times,
    times + 1,
    times + 2,
    times + 3,
  );
  if (!result.value) return null;
  return (times.ref.dwHighDateTime << 32) | times.ref.dwLowDateTime;
});
