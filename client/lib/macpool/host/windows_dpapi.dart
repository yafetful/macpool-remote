// Windows: secrets encrypted with DPAPI (CryptProtectData), through the
// `win32` and `ffi` packages that the RustDesk app already depends on.
// No RustDesk imports. Compiles on every platform; only call it on Windows.
//
// What DPAPI gives: the files are bound to the Windows user account (and
// machine). Another user, or a copy of the files on another machine,
// cannot decrypt them; any program running as the same user can. That is
// the same protection as the Windows Credential Manager, without its
// 2560-byte limit per entry (the connection details of many machines can
// exceed it).

import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import 'file_stores.dart';

/// Not defined by the `win32` package: never show a DPAPI prompt.
const _cryptProtectUiForbidden = 0x1;

/// [SecretCipher] with DPAPI in the current user's scope. [entropy] is mixed
/// into the key, so other programs using DPAPI without it cannot decrypt
/// these files by accident (it is not a secret).
class DpapiCipher implements SecretCipher {
  const DpapiCipher({this.entropy = 'io.macpool.remote/secrets/v1'});

  final String entropy;

  @override
  Uint8List protect(Uint8List plain) => _run(plain, protect: true);

  @override
  Uint8List unprotect(Uint8List sealed) => _run(sealed, protect: false);

  Uint8List _run(Uint8List data, {required bool protect}) {
    return using((Arena arena) {
      final input = _blob(arena, data);
      final entropyBlob = _blob(arena, Uint8List.fromList(entropy.codeUnits));
      final output = arena<CRYPT_INTEGER_BLOB>();
      final ok = protect
          ? CryptProtectData(input, nullptr, entropyBlob, nullptr, nullptr,
              _cryptProtectUiForbidden, output)
          : CryptUnprotectData(input, nullptr, entropyBlob, nullptr, nullptr,
              _cryptProtectUiForbidden, output);
      // Plaintext never stays in native memory longer than needed.
      if (protect) input.ref.pbData.asTypedList(data.length).fillRange(0, data.length, 0);
      if (ok == 0) {
        throw StateError(
            protect ? 'DPAPI encryption failed' : 'DPAPI decryption failed');
      }
      final out = output.ref.pbData;
      final length = output.ref.cbData;
      try {
        final bytes = out.asTypedList(length);
        final copy = Uint8List.fromList(bytes);
        if (!protect) bytes.fillRange(0, length, 0);
        return copy;
      } finally {
        LocalFree(out);
      }
    });
  }

  static Pointer<CRYPT_INTEGER_BLOB> _blob(Arena arena, Uint8List data) {
    final blob = arena<CRYPT_INTEGER_BLOB>();
    final buffer = arena<Uint8>(data.isEmpty ? 1 : data.length);
    buffer.asTypedList(data.length).setAll(0, data);
    blob.ref
      ..cbData = data.length
      ..pbData = buffer;
    return blob;
  }
}
