// Sign-in, signed-in devices and web links: the portal's client API
// document, sections 3 and 6.

import 'json.dart';

/// Client platform as the portal names it.
enum ClientPlatform {
  macOS('macOS'),
  windows('Windows'),
  android('Android'),

  /// Unknown value. Never sent: the portal records unknown values as
  /// `other` itself.
  other('other');

  const ClientPlatform(this.wire);
  final String wire;

  static ClientPlatform fromWire(Object? value) =>
      enumFromWire(value, values, (p) => p.wire, other);
}

/// Longest device name the portal accepts, in characters.
const kMaxDeviceNameLength = 100;

/// Trims [name] and cuts it to [kMaxDeviceNameLength] characters (Unicode
/// code points, so a surrogate pair is never split). Returns null when
/// nothing is left; the caller must then pick another name.
String? normalizeDeviceName(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return null;
  final runes = trimmed.runes;
  if (runes.length <= kMaxDeviceNameLength) return trimmed;
  return String.fromCharCodes(runes.take(kMaxDeviceNameLength)).trimRight();
}

/// `POST /api/client/login` (201).
class LoginStart {
  const LoginStart({
    required this.id,
    required this.code,
    required this.url,
    required this.registerUrl,
    required this.expiresIn,
    required this.interval,
  });

  /// Sign-in request id, used to poll for the token.
  final String id;

  /// Six digits to show on the waiting page; the browser shows the same.
  final String code;

  /// Open in the system browser for "Sign in".
  final String url;

  /// Open in the system browser for "Register".
  final String registerUrl;

  final Duration expiresIn;

  /// How often to poll for the token.
  final Duration interval;

  factory LoginStart.fromJson(Object? value) {
    final json = asJsonMap(value, 'login');
    return LoginStart(
      id: reqId(json, 'id'),
      code: reqString(json, 'code'),
      url: reqString(json, 'url'),
      registerUrl: reqString(json, 'register_url'),
      expiresIn: Duration(seconds: reqInt(json, 'expires_in')),
      interval: Duration(seconds: reqInt(json, 'interval')),
    );
  }

  @override
  String toString() => 'LoginStart(id: $id, expiresIn: $expiresIn)';
}

enum TokenPollState {
  /// Not decided yet in the browser: keep polling.
  pending('pending'),

  /// Allowed: the result carries the token.
  approved('approved'),

  /// The customer clicked "Don't allow": stop.
  denied('denied'),

  /// Expired, unknown id, already collected, or too many wrong verifiers:
  /// stop and offer to sign in again.
  expired('expired'),

  /// A state this client does not know. Stop polling and show a generic
  /// message.
  other('');

  const TokenPollState(this.wire);
  final String wire;

  static TokenPollState fromWire(Object? value) =>
      enumFromWire(value, values, (s) => s.wire, other);
}

/// `POST /api/client/login/{id}/token` (200).
class TokenPollResult {
  const TokenPollResult({
    required this.state,
    this.token,
    this.email,
    this.idleLifetime,
  });

  final TokenPollState state;

  /// Only with [TokenPollState.approved], and only once. Store it in the
  /// system's secure storage.
  final String? token;
  final String? email;

  /// The token expires after this long without use; each use extends it.
  final Duration? idleLifetime;

  factory TokenPollResult.fromJson(Object? value) {
    final json = asJsonMap(value, 'token');
    final state = TokenPollState.fromWire(json['state']);
    if (state != TokenPollState.approved) {
      return TokenPollResult(state: state);
    }
    return TokenPollResult(
      state: state,
      token: reqString(json, 'token'),
      email: reqString(json, 'email'),
      idleLifetime: Duration(seconds: reqInt(json, 'idle_lifetime')),
    );
  }

  @override
  String toString() => 'TokenPollResult(state: ${state.name}'
      '${token == null ? '' : ', token: <redacted>'})';
}

/// One entry of `GET /api/sessions`: a device signed in to this account.
class SignedInSession {
  const SignedInSession({
    required this.id,
    required this.deviceName,
    required this.platform,
    required this.version,
    required this.signedInAt,
    required this.lastUsedAt,
    required this.current,
  });

  /// A string; a number is accepted too and kept as a string.
  final String id;
  final String deviceName;
  final ClientPlatform platform;
  final String version;
  final DateTime signedInAt;

  /// Accurate to the hour. Nullable.
  final DateTime? lastUsedAt;

  /// Whether this is the token that made the request.
  final bool current;

  factory SignedInSession.fromJson(Object? value) {
    final json = asJsonMap(value, 'session');
    return SignedInSession(
      id: reqId(json, 'id'),
      deviceName: reqString(json, 'device_name'),
      platform: ClientPlatform.fromWire(json['platform']),
      version: reqString(json, 'version'),
      signedInAt: reqTime(json, 'signed_in_at'),
      lastUsedAt: optTime(json, 'last_used_at'),
      current: reqBool(json, 'current'),
    );
  }

  @override
  String toString() => 'SignedInSession(id: $id, current: $current)';
}

/// `POST /api/client/web-link` (201): a one-time signed-in link into the
/// portal. Valid once, for [expiresIn]; fetch it on every click, never cache.
class WebLink {
  const WebLink({required this.url, required this.expiresIn});

  final String url;
  final Duration expiresIn;

  factory WebLink.fromJson(Object? value) {
    final json = asJsonMap(value, 'web link');
    return WebLink(
      url: reqString(json, 'url'),
      expiresIn: Duration(seconds: reqInt(json, 'expires_in')),
    );
  }

  // The URL carries a one-time sign-in code.
  @override
  String toString() => 'WebLink(url: <redacted>, expiresIn: $expiresIn)';
}
