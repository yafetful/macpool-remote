// "Connect with a device code": what the customer may type. Only RustDesk's
// numeric IDs are accepted, so that a typed value can never name another ID
// server (`id@server`), force a route (`/r`) or be a host name: the session
// goes through the same servers as every MacPool Remote session.

import 'package:flutter/foundation.dart';

/// Why a typed device code is not accepted.
enum DeviceCodeProblem {
  /// Nothing typed.
  empty,

  /// Something other than digits and spaces.
  notDigits,

  /// Fewer than [kDeviceCodeMinDigits] digits.
  tooShort,

  /// More than [kDeviceCodeMaxDigits] digits.
  tooLong,
}

/// RustDesk's numeric IDs: on desktops the automatic ID is derived from
/// the MAC address (29 bits, up to 9 digits); a changed or mobile ID is a
/// random 10-digit number. IDs that customers choose themselves start with
/// a letter and are not accepted here. Below six digits is treated as
/// incomplete: a MAC-derived ID is that short for about 2 in 10 000
/// addresses, and RustDesk's own rule for chosen IDs is 6 to 16 characters.
const kDeviceCodeMinDigits = 6;
const kDeviceCodeMaxDigits = 10;

/// The result of [checkDeviceCode].
@immutable
class DeviceCodeCheck {
  const DeviceCodeCheck._(this.id, this.problem);

  /// The ID without spaces, when accepted.
  final String? id;
  final DeviceCodeProblem? problem;

  bool get ok => id != null;

  @override
  String toString() => 'DeviceCodeCheck(${problem?.name ?? 'ok'})';
}

final _digitsAndSpaces = RegExp(r'^[0-9\s]*$');
final _space = RegExp(r'\s');

/// Checks what the customer typed: digits, optionally grouped with spaces.
DeviceCodeCheck checkDeviceCode(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) {
    return const DeviceCodeCheck._(null, DeviceCodeProblem.empty);
  }
  if (!_digitsAndSpaces.hasMatch(trimmed)) {
    return const DeviceCodeCheck._(null, DeviceCodeProblem.notDigits);
  }
  final id = trimmed.replaceAll(_space, '');
  if (id.length < kDeviceCodeMinDigits) {
    return const DeviceCodeCheck._(null, DeviceCodeProblem.tooShort);
  }
  if (id.length > kDeviceCodeMaxDigits) {
    return const DeviceCodeCheck._(null, DeviceCodeProblem.tooLong);
  }
  return DeviceCodeCheck._(id, null);
}
