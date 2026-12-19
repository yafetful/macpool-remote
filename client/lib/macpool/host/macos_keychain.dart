// macOS: secrets in the user's login keychain, through Security.framework
// with dart:ffi (no plugin, no new package). No RustDesk imports. Compiles
// on every platform; only call it on macOS.
//
// The items are generic passwords with service [KeychainSecretStore.service]
// and the state layer's key as account. They are created by this app, so
// its code signature is on each item's access list: the same app, updated
// and signed with the same Developer ID, reads them without a prompt.
// Other apps get a system prompt. A build signed differently (ad hoc, a
// local debug build) is a different app to the keychain and will prompt.
//
// This uses the file-based login keychain, not the data protection
// keychain, which would need a keychain-access-groups entitlement and a
// provisioning profile in a Developer ID build.

import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter_hbb/macpool/state/storage.dart';

const _errSecSuccess = 0;
const _errSecDuplicateItem = -25299;
const _errSecItemNotFound = -25300;
const _kCFStringEncodingUTF8 = 0x08000100;

/// A keychain call failed with [status] (an OSStatus).
class KeychainException implements Exception {
  const KeychainException(this.operation, this.status);

  final String operation;
  final int status;

  @override
  String toString() => 'KeychainException($operation: $status)';
}

/// The CoreFoundation and Security functions and constants used here.
final class _Sec {
  _Sec._(this._cf, this._sec);

  factory _Sec.open() => _Sec._(
        DynamicLibrary.open(
            '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation'),
        DynamicLibrary.open(
            '/System/Library/Frameworks/Security.framework/Security'),
      );

  final DynamicLibrary _cf;
  final DynamicLibrary _sec;

  late final cfRelease = _cf.lookupFunction<Void Function(Pointer<Void>),
      void Function(Pointer<Void>)>('CFRelease');

  late final cfStringCreateWithBytes = _cf.lookupFunction<
      Pointer<Void> Function(
          Pointer<Void>, Pointer<Uint8>, IntPtr, Uint32, Uint8),
      Pointer<Void> Function(
          Pointer<Void>, Pointer<Uint8>, int, int, int)>('CFStringCreateWithBytes');

  late final cfDataCreate = _cf.lookupFunction<
      Pointer<Void> Function(Pointer<Void>, Pointer<Uint8>, IntPtr),
      Pointer<Void> Function(Pointer<Void>, Pointer<Uint8>, int)>('CFDataCreate');

  late final cfDataGetLength = _cf.lookupFunction<IntPtr Function(Pointer<Void>),
      int Function(Pointer<Void>)>('CFDataGetLength');

  late final cfDataGetBytePtr = _cf.lookupFunction<
      Pointer<Uint8> Function(Pointer<Void>),
      Pointer<Uint8> Function(Pointer<Void>)>('CFDataGetBytePtr');

  late final cfDictionaryCreate = _cf.lookupFunction<
      Pointer<Void> Function(Pointer<Void>, Pointer<Pointer<Void>>,
          Pointer<Pointer<Void>>, IntPtr, Pointer<Void>, Pointer<Void>),
      Pointer<Void> Function(Pointer<Void>, Pointer<Pointer<Void>>,
          Pointer<Pointer<Void>>, int, Pointer<Void>, Pointer<Void>)>(
    'CFDictionaryCreate',
  );

  /// Addresses of the callback structs (passed by address, not by value).
  late final keyCallBacks = _cf.lookup<Void>('kCFTypeDictionaryKeyCallBacks');
  late final valueCallBacks =
      _cf.lookup<Void>('kCFTypeDictionaryValueCallBacks');
  late final cfBooleanTrue = _cf.lookup<Pointer<Void>>('kCFBooleanTrue').value;

  late final secItemAdd = _sec.lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Pointer<Void>>),
      int Function(Pointer<Void>, Pointer<Pointer<Void>>)>('SecItemAdd');

  late final secItemCopyMatching = _sec.lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Pointer<Void>>),
      int Function(Pointer<Void>, Pointer<Pointer<Void>>)>('SecItemCopyMatching');

  late final secItemUpdate = _sec.lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Void>),
      int Function(Pointer<Void>, Pointer<Void>)>('SecItemUpdate');

  late final secItemDelete = _sec.lookupFunction<Int32 Function(Pointer<Void>),
      int Function(Pointer<Void>)>('SecItemDelete');

  /// The value of an exported `CFStringRef` constant.
  Pointer<Void> _constant(String name) =>
      _sec.lookup<Pointer<Void>>(name).value;

  late final kSecClass = _constant('kSecClass');
  late final kSecClassGenericPassword = _constant('kSecClassGenericPassword');
  late final kSecAttrService = _constant('kSecAttrService');
  late final kSecAttrAccount = _constant('kSecAttrAccount');
  late final kSecAttrLabel = _constant('kSecAttrLabel');
  late final kSecValueData = _constant('kSecValueData');
  late final kSecReturnData = _constant('kSecReturnData');
  late final kSecMatchLimit = _constant('kSecMatchLimit');
  late final kSecMatchLimitOne = _constant('kSecMatchLimitOne');
}

/// Owns the CF objects created for one call and releases them at the end.
class _Scope {
  _Scope(this.sec, this.arena);

  final _Sec sec;
  final Arena arena;
  final List<Pointer<Void>> _owned = [];

  Pointer<Void> _own(Pointer<Void> p, String what) {
    if (p == nullptr) throw StateError('could not create $what');
    _owned.add(p);
    return p;
  }

  Pointer<Void> string(String s) {
    final bytes = utf8.encode(s);
    final buf = arena<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    buf.asTypedList(bytes.length).setAll(0, bytes);
    return _own(
        sec.cfStringCreateWithBytes(
            nullptr, buf, bytes.length, _kCFStringEncodingUTF8, 0),
        'string');
  }

  /// CFData with a copy of [bytes]; the native buffer is wiped afterwards.
  Pointer<Void> data(Uint8List bytes) {
    final buf = arena<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    final view = buf.asTypedList(bytes.length)..setAll(0, bytes);
    final data = sec.cfDataCreate(nullptr, buf, bytes.length);
    view.fillRange(0, bytes.length, 0);
    return _own(data, 'data');
  }

  Pointer<Void> dictionary(List<(Pointer<Void>, Pointer<Void>)> entries) {
    final keys = arena<Pointer<Void>>(entries.length);
    final values = arena<Pointer<Void>>(entries.length);
    for (var i = 0; i < entries.length; i++) {
      keys[i] = entries[i].$1;
      values[i] = entries[i].$2;
    }
    return _own(
        sec.cfDictionaryCreate(nullptr, keys, values, entries.length,
            sec.keyCallBacks, sec.valueCallBacks),
        'dictionary');
  }

  void releaseAll() {
    for (final p in _owned.reversed) {
      sec.cfRelease(p);
    }
    _owned.clear();
  }
}

/// [SecretStore] in the macOS login keychain.
///
/// The calls are synchronous FFI calls on the calling isolate; they are
/// short, but a keychain prompt (only for a differently signed build)
/// blocks until it is answered.
class KeychainSecretStore implements SecretStore {
  KeychainSecretStore({
    this.service = 'io.macpool.remote',
    this.label = 'MacPool Remote',
  });

  /// `kSecAttrService` of every item (the bundle identifier).
  final String service;

  /// Shown as the item's name in Keychain Access.
  final String label;

  _Sec? _sec;
  _Sec get _lib => _sec ??= _Sec.open();

  T _call<T>(T Function(_Scope scope) body) => using((Arena arena) {
        final scope = _Scope(_lib, arena);
        try {
          return body(scope);
        } finally {
          scope.releaseAll();
        }
      });

  List<(Pointer<Void>, Pointer<Void>)> _item(_Scope s, String key) => [
        (_lib.kSecClass, _lib.kSecClassGenericPassword),
        (_lib.kSecAttrService, s.string(service)),
        (_lib.kSecAttrAccount, s.string(key)),
      ];

  @override
  Future<String?> read(String key) async => _call((s) {
        final query = s.dictionary([
          ..._item(s, key),
          (_lib.kSecReturnData, _lib.cfBooleanTrue),
          (_lib.kSecMatchLimit, _lib.kSecMatchLimitOne),
        ]);
        final result = s.arena<Pointer<Void>>()..value = nullptr;
        final status = _lib.secItemCopyMatching(query, result);
        if (status == _errSecItemNotFound) return null;
        if (status != _errSecSuccess) {
          throw KeychainException('read', status);
        }
        final data = result.value;
        if (data == nullptr) return null;
        try {
          final length = _lib.cfDataGetLength(data);
          final bytes = _lib.cfDataGetBytePtr(data).asTypedList(length);
          return utf8.decode(bytes);
        } finally {
          _lib.cfRelease(data);
        }
      });

  @override
  Future<void> write(String key, String value) async => _call((s) {
        final plain = Uint8List.fromList(utf8.encode(value));
        final Pointer<Void> data;
        try {
          data = s.data(plain);
        } finally {
          plain.fillRange(0, plain.length, 0);
        }
        final query = s.dictionary(_item(s, key));
        final update = s.dictionary([(_lib.kSecValueData, data)]);
        var status = _lib.secItemUpdate(query, update);
        if (status == _errSecItemNotFound) {
          final attributes = s.dictionary([
            ..._item(s, key),
            (_lib.kSecAttrLabel, s.string(label)),
            (_lib.kSecValueData, data),
          ]);
          status = _lib.secItemAdd(attributes, nullptr);
          // Added by someone else in between: update that one.
          if (status == _errSecDuplicateItem) {
            status = _lib.secItemUpdate(query, update);
          }
        }
        if (status != _errSecSuccess) {
          throw KeychainException('write', status);
        }
      });

  @override
  Future<void> delete(String key) async => _call((s) {
        final status = _lib.secItemDelete(s.dictionary(_item(s, key)));
        if (status != _errSecSuccess && status != _errSecItemNotFound) {
          throw KeychainException('delete', status);
        }
      });

  @override
  String toString() => 'KeychainSecretStore($service)';
}
