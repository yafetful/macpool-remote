import 'dart:convert';
import 'dart:math';

// `crypto` is in the RustDesk tree's pubspec.lock only as a transitive
// dependency. Remove this ignore once it is declared in pubspec.yaml.
// ignore: depend_on_referenced_packages
import 'package:crypto/crypto.dart';

/// PKCE (RFC 7636, method S256) for the sign-in flow.
///
/// The verifier must stay in memory only: never persist or log it.
class Pkce {
  Pkce._(this.verifier) : challenge = challengeFor(verifier);

  static const minLength = 43;
  static const maxLength = 128;
  static const defaultLength = 64;

  /// The unreserved characters RFC 7636 allows in a verifier.
  static const charset =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';

  final String verifier;

  /// Unpadded base64url of SHA-256(verifier): always 43 characters.
  final String challenge;

  /// Generates a fresh verifier with a cryptographically secure RNG.
  ///
  /// [random] is for tests only; it defaults to [Random.secure].
  factory Pkce.generate({int length = defaultLength, Random? random}) {
    if (length < minLength || length > maxLength) {
      throw RangeError.range(length, minLength, maxLength, 'length');
    }
    final rng = random ?? Random.secure();
    final buf = StringBuffer();
    for (var i = 0; i < length; i++) {
      // charset has 66 characters; nextInt is uniform, so there is no bias.
      buf.write(charset[rng.nextInt(charset.length)]);
    }
    return Pkce._(buf.toString());
  }

  /// Wraps an existing verifier. Throws [FormatException] if it is not 43 to
  /// 128 characters from [charset].
  factory Pkce.fromVerifier(String verifier) {
    if (!isValidVerifier(verifier)) {
      throw const FormatException('invalid PKCE verifier');
    }
    return Pkce._(verifier);
  }

  static bool isValidVerifier(String v) =>
      v.length >= minLength &&
      v.length <= maxLength &&
      v.split('').every(charset.contains);

  static String challengeFor(String verifier) {
    final digest = sha256.convert(ascii.encode(verifier));
    return base64Url.encode(digest.bytes).replaceAll('=', '');
  }

  @override
  String toString() => 'Pkce(verifier: <redacted>, challenge: $challenge)';
}
