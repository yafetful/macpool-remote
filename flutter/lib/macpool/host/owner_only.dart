// Owner-only permissions for the client's own files on macOS and Linux:
// chmod(2) from the C library through dart:ffi (dart:io cannot change a
// file's mode). No RustDesk imports. On Windows, and wherever the call is
// not available, these do nothing.

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Read and write for the owner only.
const kOwnerOnlyFileMode = 0x180; // 0600

/// Read, write and search for the owner only.
const kOwnerOnlyDirectoryMode = 0x1c0; // 0700

typedef _ChmodDart = int Function(Pointer<Utf8> path, int mode);

/// Null when not on macOS or Linux, or when chmod cannot be found.
final _ChmodDart? _chmod = () {
  if (!Platform.isMacOS && !Platform.isLinux) return null;
  try {
    final libc = DynamicLibrary.process();
    // mode_t is 16 bits on macOS and 32 bits on Linux.
    return Platform.isMacOS
        ? libc.lookupFunction<Int32 Function(Pointer<Utf8>, Uint16),
            _ChmodDart>('chmod')
        : libc.lookupFunction<Int32 Function(Pointer<Utf8>, Uint32),
            _ChmodDart>('chmod');
  } catch (_) {
    return null;
  }
}();

/// Whether [restrictToOwner] changes anything on this platform.
bool get ownerOnlyModesApply => _chmod != null;

/// Sets [path]'s permission bits to [mode]. Best effort: returns whether it
/// was done; false on Windows, for a missing path, or when chmod fails.
bool restrictToOwner(String path, int mode) {
  final chmod = _chmod;
  if (chmod == null) return false;
  final native = path.toNativeUtf8();
  try {
    return chmod(native, mode) == 0;
  } finally {
    malloc.free(native);
  }
}
