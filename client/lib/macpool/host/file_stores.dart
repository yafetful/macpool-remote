// File-backed implementations of the state layer's storage interfaces.
// Pure dart:io, no RustDesk imports. The directory is resolved lazily
// (path_provider is asynchronous), so the stores and the controllers built
// on them can be created synchronously at start-up.
//
// On macOS and Linux the files are readable and writable by the owner only
// (0600) and the secret directory is the owner's only (0700), also when they
// already existed with wider permissions (owner_only.dart). No change on
// Windows.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_hbb/macpool/state/storage.dart';

import 'owner_only.dart';

/// Runs operations one after another.
class _Serial {
  Future<void> _tail = Future.value();

  Future<T> run<T>(Future<T> Function() op) {
    final done = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        done.complete(await op());
      } catch (e, s) {
        done.completeError(e, s);
      }
    });
    return done.future;
  }
}

/// Writes [bytes] to [file] through a temporary file in the same directory
/// and a rename, so that a crash leaves either the old or the new content.
/// The temporary file is made owner-only before anything is written to it,
/// so the content is never readable by others, and the rename gives [file]
/// that mode even if it had a wider one.
Future<void> _writeAtomically(File file, List<int> bytes) async {
  await file.parent.create(recursive: true);
  final tmp = File('${file.path}.tmp');
  await tmp.create();
  restrictToOwner(tmp.path, kOwnerOnlyFileMode);
  await tmp.writeAsBytes(bytes, flush: true);
  await tmp.rename(file.path);
}

/// [CacheStore] in one JSON file (an object of string values). The file is
/// read once, on first use; every change rewrites it. A file that cannot be
/// read or parsed counts as empty (it only holds cached data).
class FileCacheStore implements CacheStore {
  FileCacheStore(Future<File> Function() file) : _file = file;

  final Future<File> Function() _file;
  final _serial = _Serial();
  Map<String, String>? _values;

  Future<Map<String, String>> _load() async {
    final loaded = _values;
    if (loaded != null) return loaded;
    final values = <String, String>{};
    try {
      final file = await _file();
      if (await file.exists()) {
        // A file from an earlier version may be readable by others.
        restrictToOwner(file.path, kOwnerOnlyFileMode);
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (k is String && v is String) values[k] = v;
          });
        }
      }
    } catch (_) {
      // Unreadable cache: start empty; the next write replaces the file.
    }
    return _values = values;
  }

  Future<void> _save(Map<String, String> values) async =>
      _writeAtomically(await _file(), utf8.encode(jsonEncode(values)));

  @override
  Future<String?> read(String key) =>
      _serial.run(() async => (await _load())[key]);

  @override
  Future<void> write(String key, String value) => _serial.run(() async {
        final values = await _load();
        values[key] = value;
        await _save(values);
      });

  @override
  Future<void> delete(String key) => _serial.run(() async {
        final values = await _load();
        if (values.remove(key) != null) await _save(values);
      });

  @override
  String toString() => 'FileCacheStore(${_values?.length ?? '?'} entries)';
}

/// Encrypts and decrypts secrets for [EncryptedFileSecretStore]. The
/// Windows implementation is DPAPI (windows_dpapi.dart).
abstract class SecretCipher {
  Uint8List protect(Uint8List plain);

  /// Throws when [sealed] cannot be decrypted (other user, other machine,
  /// damaged file).
  Uint8List unprotect(Uint8List sealed);
}

/// [SecretStore] with one encrypted file per key in a directory. Keys are
/// the state layer's fixed names (`macpool.token`, ...); other characters
/// than letters, digits, `.`, `_` and `-` are not allowed in them.
///
/// Read failures (unreadable file, failed decryption) are thrown; the state
/// layer's MacPoolStorage treats them as "nothing stored".
class EncryptedFileSecretStore implements SecretStore {
  EncryptedFileSecretStore(Future<Directory> Function() directory, this.cipher)
      : _directory = directory;

  final Future<Directory> Function() _directory;
  final SecretCipher cipher;
  final _serial = _Serial();

  static final _keyPattern = RegExp(r'^[A-Za-z0-9._-]+$');

  Future<File> _fileOf(String key) async {
    if (!_keyPattern.hasMatch(key) || key.startsWith('.')) {
      throw ArgumentError.value(key, 'key', 'not a valid secret name');
    }
    final dir = await _directory();
    return File('${dir.path}${Platform.pathSeparator}$key.secret');
  }

  /// Makes the directory and [file] (when they exist) the owner's only.
  void _restrict(File file) {
    restrictToOwner(file.parent.path, kOwnerOnlyDirectoryMode);
    restrictToOwner(file.path, kOwnerOnlyFileMode);
  }

  @override
  Future<String?> read(String key) => _serial.run(() async {
        final file = await _fileOf(key);
        if (!await file.exists()) return null;
        _restrict(file);
        final plain = cipher.unprotect(await file.readAsBytes());
        try {
          return utf8.decode(plain);
        } finally {
          plain.fillRange(0, plain.length, 0);
        }
      });

  @override
  Future<void> write(String key, String value) => _serial.run(() async {
        final file = await _fileOf(key);
        final plain = Uint8List.fromList(utf8.encode(value));
        try {
          await file.parent.create(recursive: true);
          restrictToOwner(file.parent.path, kOwnerOnlyDirectoryMode);
          await _writeAtomically(file, cipher.protect(plain));
        } finally {
          plain.fillRange(0, plain.length, 0);
        }
      });

  @override
  Future<void> delete(String key) => _serial.run(() async {
        final file = await _fileOf(key);
        if (await file.exists()) await file.delete();
      });

  @override
  String toString() => 'EncryptedFileSecretStore';
}
