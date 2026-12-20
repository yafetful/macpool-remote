// Android: what the MacPool host asks of the app's native side, over the
// method channel RustDesk's Android app already has ("mChannel"). The
// Kotlin side is client/android/kotlin/MacPoolChannel.kt, which the rebrand
// copies next to upstream's MainActivity and calls first in its channel
// handler. No RustDesk imports: only Flutter's MethodChannel, so the tests
// run with a fake channel.

import 'package:flutter/services.dart';
import 'package:flutter_hbb/macpool/state/storage.dart';

/// The name of the RustDesk Android app's method channel
/// (`MainActivity.channelTag`; Dart's `PlatformFFI` uses the same).
const kRustDeskAndroidChannel = 'mChannel';

/// The device name and "back to the background".
class MacPoolAndroidApp {
  const MacPoolAndroidApp(
      {MethodChannel channel = const MethodChannel(kRustDeskAndroidChannel)})
      : _channel = channel;

  final MethodChannel _channel;

  /// How long [deviceName] waits for the native side before giving up.
  static const deviceNameTimeout = Duration(seconds: 2);

  /// The phone's name for the portal's list of signed-in devices: the name
  /// the customer gave it in the system settings, else maker and model
  /// (`Platform.localHostname` is "localhost" on Android). Null when the
  /// native side does not answer; the session controller then uses its
  /// fallback name.
  Future<String?> deviceName() async {
    try {
      final name = await _channel
          .invokeMethod<String>('macpool_device_name')
          .timeout(deviceNameTimeout);
      final trimmed = name?.trim();
      return trimmed == null || trimmed.isEmpty ? null : trimmed;
    } catch (_) {
      return null;
    }
  }

  /// Moves the app's task to the background, as the system back button
  /// does at the root of other Android apps (the app keeps running and
  /// comes back as it was left). False when the native side refused.
  Future<bool> moveTaskToBack() async {
    try {
      return await _channel.invokeMethod<bool>('macpool_move_task_to_back') ??
          false;
    } catch (_) {
      return false;
    }
  }
}

/// [SecretStore] backed by the Android Keystore: each secret is encrypted
/// with AES-256-GCM under a Keystore key that never leaves the Keystore
/// (hardware-backed where the phone has a TEE or secure element) and kept
/// as one file in the app's private no-backup directory, by the native side.
///
/// Android 5.1 (API 22) has no Keystore AES: there the native side says it
/// is not available and secrets are kept in memory only (the customer signs
/// in again after the app was closed); nothing is written in plain text.
///
/// Read failures (a file the key cannot open, a native error) are thrown;
/// MacPoolStorage treats them as "nothing stored".
class AndroidKeystoreSecretStore implements SecretStore {
  AndroidKeystoreSecretStore(
      {MethodChannel channel = const MethodChannel(kRustDeskAndroidChannel)})
      : _channel = channel;

  final MethodChannel _channel;
  final _memory = InMemorySecretStore();
  Future<bool>? _available;

  /// The state layer's fixed key names; the native side checks the same.
  static final _keyPattern = RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9._-]*$');

  /// Whether the Keystore is used (asked once). False: memory only.
  Future<bool> get usesKeystore => _available ??= () async {
        try {
          return await _channel
                  .invokeMethod<bool>('macpool_secret_available') ==
              true;
        } catch (_) {
          return false;
        }
      }();

  static String _check(String key) {
    if (!_keyPattern.hasMatch(key)) {
      throw ArgumentError.value(key, 'key', 'not a valid secret name');
    }
    return key;
  }

  @override
  Future<String?> read(String key) async {
    _check(key);
    if (!await usesKeystore) return _memory.read(key);
    return _channel.invokeMethod<String>('macpool_secret_read', {'key': key});
  }

  @override
  Future<void> write(String key, String value) async {
    _check(key);
    if (!await usesKeystore) return _memory.write(key, value);
    await _channel.invokeMethod<void>(
        'macpool_secret_write', {'key': key, 'value': value});
  }

  @override
  Future<void> delete(String key) async {
    _check(key);
    if (!await usesKeystore) return _memory.delete(key);
    await _channel.invokeMethod<void>('macpool_secret_delete', {'key': key});
  }

  @override
  String toString() => 'AndroidKeystoreSecretStore';
}
