import 'dart:convert';

import 'package:flutter_hbb/macpool/host/session_events.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?>? _report(String type, String title, String text,
        {bool connected = false}) =>
    sessionReportForMsgbox('862419305',
        type: type, title: title, text: text, connected: connected);

void main() {
  group('which message boxes a session window reports', () {
    test('a login is "connected"', () {
      expect(
          _report('success', 'Successful', 'Connected, waiting for image...'),
          {'peer_id': '862419305', 'kind': 'connected', 'connected': false});
    });

    test('connection and login errors, a rejected password, relay hints', () {
      for (final (type, title, text) in [
        ('error', 'Connection Error', 'Remote desktop is offline'),
        ('error', 'Connection Error', 'Reset by the peer'),
        ('error', 'Login Error', 'Offline'),
        ('re-input-password', 'Wrong Password', 'Do you want to enter again?'),
        ('relay-hint', 'Connection Error', 'Failed to connect'),
        ('relay-hint2', 'Connection Error', 'Failed to connect'),
      ]) {
        final r = _report(type, title, text, connected: true);
        expect(r, isNotNull, reason: type);
        expect(r!['kind'], 'error');
        expect(r['type'], type);
        expect(r['title'], title);
        expect(r['text'], text);
        expect(r['connected'], isTrue);
      }
    });

    test('everything that lets the session go on is not reported', () {
      for (final (type, title) in [
        ('input-password', 'Password Required'),
        ('input-2fa', 'Wrong 2FA Code'),
        ('restarting', 'Restarting remote device'),
        ('restarting-show', 'Connecting...'),
        ('wait-remote-accept-nook', 'Prompt'),
        ('on-uac', 'Prompt'),
        ('elevation-error', 'Elevation Error'),
        ('error', 'Privacy mode'),
        ('info', 'Close'),
        ('connecting', 'Connecting...'),
      ]) {
        expect(_report(type, title, 'x'), isNull, reason: '$type $title');
      }
    });
  });

  group('decodeSessionEvent', () {
    test('reads what the session window sends (JSON text)', () {
      final error = decodeSessionEvent(
          kMacPoolSessionEventMethod,
          jsonEncode(_report('error', 'Connection Error', 'Timeout',
              connected: true)))!;
      expect(error.kind, SessionEventKind.error);
      expect(error.peerId, '862419305');
      expect(error.type, 'error');
      expect(error.text, 'Timeout');
      expect(error.connected, isTrue);

      final connected = decodeSessionEvent(kMacPoolSessionEventMethod,
          jsonEncode(_report('success', 'Successful', '')))!;
      expect(connected.kind, SessionEventKind.connected);

      final closed = decodeSessionEvent(kMacPoolSessionEventMethod,
          jsonEncode(sessionReportForClose('862 419 305', connected: false)))!;
      expect(closed.kind, SessionEventKind.closed);
      expect(closed.peerId, '862419305');
      expect(closed.connected, isFalse);
    });

    test('other methods and other shapes are not session events', () {
      expect(decodeSessionEvent('main_window_on_top', '{}'), isNull);
      expect(
          decodeSessionEvent(kMacPoolSessionEventMethod, 'not json'), isNull);
      expect(decodeSessionEvent(kMacPoolSessionEventMethod, '[]'), isNull);
      expect(
          decodeSessionEvent(kMacPoolSessionEventMethod,
              jsonEncode({'peer_id': '', 'kind': 'closed'})),
          isNull);
      expect(
          decodeSessionEvent(kMacPoolSessionEventMethod,
              jsonEncode({'peer_id': '1', 'kind': 'other'})),
          isNull);
      // A map is accepted as well.
      expect(
          decodeSessionEvent(
              kMacPoolSessionEventMethod, {'peer_id': '1', 'kind': 'closed'}),
          isNotNull);
    });
  });
}
