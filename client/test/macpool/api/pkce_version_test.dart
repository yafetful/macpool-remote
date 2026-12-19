import 'dart:math';

import 'package:flutter_hbb/macpool/api/pkce.dart';
import 'package:flutter_hbb/macpool/api/version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Pkce', () {
    test('RFC 7636 appendix B test vector', () {
      final p =
          Pkce.fromVerifier('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk');
      expect(p.challenge, 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM');
    });

    test('generated verifier and challenge have the required shape', () {
      final allowed = RegExp(r'^[A-Za-z0-9\-._~]+$');
      for (final len in [Pkce.minLength, Pkce.defaultLength, Pkce.maxLength]) {
        final p = Pkce.generate(length: len);
        expect(p.verifier.length, len);
        expect(allowed.hasMatch(p.verifier), isTrue);
        expect(p.challenge.length, 43);
        expect(p.challenge.contains('='), isFalse);
        expect(RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(p.challenge), isTrue);
        expect(p.challenge, Pkce.challengeFor(p.verifier));
      }
    });

    test('verifiers differ between calls', () {
      expect(Pkce.generate().verifier, isNot(Pkce.generate().verifier));
    });

    test('every character of the charset can occur', () {
      final p = Pkce.generate(length: 128, random: Random(1));
      final seen = <String>{};
      for (var i = 0; i < 20; i++) {
        seen.addAll(
            Pkce.generate(length: 128, random: Random(i)).verifier.split(''));
      }
      expect(seen, Pkce.charset.split('').toSet());
      expect(p.verifier.length, 128);
    });

    test('length bounds', () {
      expect(() => Pkce.generate(length: 42), throwsRangeError);
      expect(() => Pkce.generate(length: 129), throwsRangeError);
      expect(() => Pkce.fromVerifier('short'), throwsFormatException);
      expect(() => Pkce.fromVerifier('${'a' * 42}!'), throwsFormatException);
    });
  });

  group('AppVersion', () {
    test('parses three numeric parts only', () {
      expect(AppVersion.tryParse('2.0.0'), const AppVersion(2, 0, 0));
      expect(AppVersion.tryParse(' 10.20.30 '), const AppVersion(10, 20, 30));
      for (final bad in [
        null,
        '',
        '2',
        '2.0',
        '2.0.0.1',
        'v2.0.0',
        '2.0.0-beta',
        '2.0.0+73',
        '2.x.0',
        '-1.0.0'
      ]) {
        expect(AppVersion.tryParse(bad), isNull, reason: '$bad');
      }
    });

    test('compares numerically part by part', () {
      AppVersion v(String s) => AppVersion.tryParse(s)!;
      expect(v('2.10.0') > v('2.9.9'), isTrue);
      expect(v('2.0.10') > v('2.0.9'), isTrue);
      expect(v('10.0.0') > v('9.99.99'), isTrue);
      expect(v('1.2.3') < v('1.3.0'), isTrue);
      expect(v('1.2.3').compareTo(v('1.2.3')), 0);
      expect(v('01.2.3'), v('1.2.3'));
    });
  });
}
