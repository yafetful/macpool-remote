import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../api/fixtures.dart';
import 'harness.dart';

const _id = 'efd93e24-3850-47be-aeb0-baf5ea68002c';
const _peer = '862419305';
const _orderRoute = 'GET /api/orders/$_id';

Map<String, dynamic> _exhausted() => orderJson(
    rdHub:
        rdHubJson(traffic: trafficJson(used: 100000000000, exhausted: true)));

/// Signed in with one machine that can connect, and the controller.
SessionOutcomeController _setUp(Harness h) {
  h.portal.standard();
  h.portal.json(_orderRoute, orderJson());
  h.run(h.storeToken);
  final m = h.machines();
  h.run(h.session.start);
  h.flush();
  final c = SessionOutcomeController(machines: m, now: h.now);
  addTearDown(c.dispose);
  return c;
}

SessionEvent _error(String text,
        {String type = 'error', bool connected = false}) =>
    SessionEvent.error(_peer,
        type: type,
        title: 'Connection Error',
        text: text,
        connected: connected);

void main() {
  group('upstreamFailureOf', () {
    test('maps the texts the Rust core sends', () {
      final cases = {
        'Remote desktop is offline': UpstreamFailure.offline,
        'ID does not exist': UpstreamFailure.idNotFound,
        'Failed to connect to rendezvous server':
            UpstreamFailure.relayUnreachable,
        'Failed to connect via relay server: io error':
            UpstreamFailure.relayUnreachable,
        'Timeout': UpstreamFailure.timeout,
        'Connection timed out (os error 60)': UpstreamFailure.timeout,
        'Reset by the peer': UpstreamFailure.refused,
        'Connection refused (os error 111)': UpstreamFailure.refused,
        'An existing connection was forcibly closed (os error 10054)':
            UpstreamFailure.refused,
        'Key mismatch': UpstreamFailure.other,
        'Something new': UpstreamFailure.other,
      };
      cases.forEach((text, failure) {
        expect(upstreamFailureOf('error', text), failure, reason: text);
      });
      expect(
          upstreamFailureOf('re-input-password', 'Do you want to enter again?'),
          UpstreamFailure.wrongPassword);
    });
  });

  group('checkDeviceCode', () {
    test('accepts digits, grouped or not', () {
      expect(checkDeviceCode('862419305').id, '862419305');
      expect(checkDeviceCode(' 862 419 305 ').id, '862419305');
      expect(checkDeviceCode('1 234 567 890').id, '1234567890');
      expect(checkDeviceCode('123456').id, '123456');
    });

    test('refuses everything that could name another server or route', () {
      for (final input in [
        '862419305@other.example.com',
        '862419305/r',
        r'862419305\r',
        'host.example.com',
        'abc123456',
        '862-419-305',
      ]) {
        final c = checkDeviceCode(input);
        expect(c.ok, isFalse, reason: input);
        expect(c.problem, DeviceCodeProblem.notDigits, reason: input);
      }
    });

    test('empty, too short, too long', () {
      expect(checkDeviceCode('  ').problem, DeviceCodeProblem.empty);
      expect(checkDeviceCode('862 41').problem, DeviceCodeProblem.tooShort);
      expect(checkDeviceCode('12345678901').problem, DeviceCodeProblem.tooLong);
    });
  });

  group('MachinesController.readOrder', () {
    test('reads the order and shows it in the list', () {
      withHarness((h) {
        final c = _setUp(h);
        h.portal.json(_orderRoute, _exhausted());
        final r = h.run(() => c.machines.readOrder(_id));
        expect(r.status, OrderReadStatus.ok);
        expect(
            c.machines.entry(_id)!.view.status, MachineStatus.trafficExhausted);
      });
    });

    test('404 no_such_order is "gone" and reads the list again', () {
      withHarness((h) {
        final c = _setUp(h);
        final before = h.portal.count('GET /api/orders');
        h.portal.on(_orderRoute, (_) => errorResponse(404, 'no_such_order'));
        final r = h.run(() => c.machines.readOrder(_id));
        expect(r.status, OrderReadStatus.gone);
        h.flush();
        expect(h.portal.count('GET /api/orders'), before + 1);
      });
    });

    test('a network failure leaves the list; 401 signs out', () {
      withHarness((h) {
        final c = _setUp(h);
        h.portal.on(_orderRoute, networkDown);
        expect(h.run(() => c.machines.readOrder(_id)).status,
            OrderReadStatus.failed);
        expect(c.machines.entry(_id), isNotNull);
        h.portal.on(_orderRoute, (_) => errorResponse(401, 'not_signed_in'));
        expect(h.run(() => c.machines.readOrder(_id)).status,
            OrderReadStatus.signedOut);
        h.flush();
        expect(h.session.isSignedIn, isFalse);
      });
    });

    test('the time a switch to "on" settled is kept, also after dismissing',
        () {
      withHarness((h) {
        final c = _setUp(h);
        final m = c.machines;
        h.portal.json(
            'POST /api/orders/$_id/rd-hub', {'order_id': _id, 'on': true}, 202);
        m.setAcceleration(_id, true).ignore();
        h.flush();
        h.elapse(kRdHubSettlePollInterval);
        expect(m.acceleration(_id)!.phase, AccelerationPhase.settled);
        expect(m.accelerationSettledOnAt(_id),
            Harness.t0.add(kRdHubSettlePollInterval));
        m.dismissAcceleration(_id);
        expect(m.accelerationSettledOnAt(_id), isNotNull);
      });
    });

    test('switching off records nothing', () {
      withHarness((h) {
        final c = _setUp(h);
        final m = c.machines;
        h.portal.json('POST /api/orders/$_id/rd-hub',
            {'order_id': _id, 'on': false}, 202);
        h.portal.json(_orderRoute, orderJson(rdHub: rdHubJson(on: false)));
        m.setAcceleration(_id, false).ignore();
        h.flush();
        h.elapse(kRdHubSettlePollInterval);
        expect(m.acceleration(_id)!.phase, AccelerationPhase.settled);
        expect(m.accelerationSettledOnAt(_id), isNull);
      });
    });
  });

  group('what is shown, and when (rule 4)', () {
    test('a session not started here is ignored', () {
      withHarness((h) {
        final c = _setUp(h);
        expect(c.handle(_error('Timeout')), isFalse);
        expect(c.handle(const SessionEvent.closed(_peer)), isFalse);
        expect(c.current, isNull);
        expect(h.portal.count(_orderRoute), 0);
      });
    });

    test('closing a working session shows nothing and reads nothing', () {
      withHarness((h) {
        final c = _setUp(h);
        c.sessionStarted(_peer, orderId: _id);
        c.handle(const SessionEvent.connected(_peer));
        expect(c.handle(const SessionEvent.closed(_peer, connected: true)),
            isFalse);
        expect(c.current, isNull);
        expect(h.portal.count(_orderRoute), 0);
      });
    });

    test('an error that RustDesk recovered from (reconnected) is forgotten',
        () {
      withHarness((h) {
        final c = _setUp(h);
        c.sessionStarted(_peer, orderId: _id);
        c.handle(const SessionEvent.connected(_peer));
        c.handle(_error('Reset by the peer', connected: true));
        h.flush();
        expect(h.portal.count(_orderRoute), 1);
        c.handle(const SessionEvent.connected(_peer));
        // The pending second read is dropped.
        h.elapse(kExhaustedRecheckDelay);
        expect(h.portal.count(_orderRoute), 1);
        expect(c.handle(const SessionEvent.closed(_peer, connected: true)),
            isFalse);
        expect(c.current, isNull);
      });
    });

    test('nothing is shown while the session window is still open', () {
      withHarness((h) {
        final c = _setUp(h);
        h.portal.json(_orderRoute, _exhausted());
        c.sessionStarted(_peer, orderId: _id);
        expect(c.handle(_error('Reset by the peer')), isFalse);
        h.flush();
        expect(c.current, isNull);
        expect(c.handle(const SessionEvent.closed(_peer)), isTrue);
        expect(c.current!.reason, OutcomeReason.trafficExhausted);
      });
    });

    test('an outcome is shown once; dismiss hides it', () {
      withHarness((h) {
        final c = _setUp(h);
        h.portal.json(_orderRoute, _exhausted());
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Timeout'));
        h.flush();
        expect(c.handle(const SessionEvent.closed(_peer)), isTrue);
        final first = c.current!;
        // A second close report for the same session changes nothing.
        expect(c.handle(const SessionEvent.closed(_peer)), isFalse);
        expect(c.current, same(first));
        c.dismiss();
        expect(c.current, isNull);
      });
    });

    test('connecting the same machine again hides its outcome', () {
      withHarness((h) {
        final c = _setUp(h);
        h.portal.json(_orderRoute, _exhausted());
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Timeout'));
        h.flush();
        c.handle(const SessionEvent.closed(_peer));
        expect(c.current, isNotNull);
        c.sessionStarted(_peer, orderId: _id);
        expect(c.current, isNull);
      });
    });

    test('"could not connect" vs "the session ended"', () {
      withHarness((h) {
        final c = _setUp(h);
        h.portal.json(_orderRoute, _exhausted());
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Timeout'));
        h.flush();
        c.handle(const SessionEvent.closed(_peer));
        expect(c.current!.hadConnected, isFalse);

        c.sessionStarted(_peer, orderId: _id);
        c.handle(const SessionEvent.connected(_peer));
        c.handle(_error('Reset by the peer', connected: true));
        h.flush();
        c.handle(const SessionEvent.closed(_peer, connected: true));
        expect(c.current!.hadConnected, isTrue);
        expect(c.current!.serial, greaterThan(1));
      });
    });

    test('signing out hides the outcome and stops reading', () {
      withHarness((h) {
        final c = _setUp(h);
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Timeout'));
        h.flush();
        c.handle(const SessionEvent.closed(_peer));
        expect(c.current!.reason, OutcomeReason.checking);
        h.run(h.session.signOut);
        h.flush();
        expect(c.current, isNull);
        final reads = h.portal.count(_orderRoute);
        h.elapse(kExhaustedRecheckDelay);
        expect(h.portal.count(_orderRoute), reads);
      });
    });
  });

  group('finding the reason (rule 2)', () {
    test('traffic used up on the first read', () {
      withHarness((h) {
        final c = _setUp(h);
        h.portal.json(_orderRoute, _exhausted());
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Reset by the peer'));
        h.flush();
        c.handle(const SessionEvent.closed(_peer));
        expect(c.current!.reason, OutcomeReason.trafficExhausted);
        expect(h.portal.count(_orderRoute), 1);
        // The list shows the order as read.
        expect(
            c.machines.entry(_id)!.view.status, MachineStatus.trafficExhausted);
      });
    });

    test('traffic reported used up only on the second read, a minute later',
        () {
      withHarness((h) {
        final c = _setUp(h);
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Reset by the peer'));
        h.flush();
        c.handle(const SessionEvent.closed(_peer));
        expect(c.current!.reason, OutcomeReason.checking);
        expect(h.portal.count(_orderRoute), 1);
        h.portal.json(_orderRoute, _exhausted());
        h.elapse(kExhaustedRecheckDelay - const Duration(seconds: 1));
        expect(h.portal.count(_orderRoute), 1);
        expect(c.current!.reason, OutcomeReason.checking);
        h.elapse(const Duration(seconds: 1));
        expect(h.portal.count(_orderRoute), 2);
        expect(c.current!.reason, OutcomeReason.trafficExhausted);
      });
    });

    test('no traffic at all ("on" with total 0) counts as used up', () {
      withHarness((h) {
        final c = _setUp(h);
        h.portal.json(
            _orderRoute,
            orderJson(
                rdHub: rdHubJson(
                    giftGb: 0, traffic: trafficJson(total: 0, used: 0))));
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Timeout'));
        h.flush();
        c.handle(const SessionEvent.closed(_peer));
        expect(c.current!.reason, OutcomeReason.trafficExhausted);
      });
    });

    test('not used up on both reads: RustDesk\'s own reason', () {
      withHarness((h) {
        final c = _setUp(h);
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Remote desktop is offline'));
        h.flush();
        h.elapse(kExhaustedRecheckDelay);
        c.handle(const SessionEvent.closed(_peer));
        final o = c.current!;
        expect(o.reason, OutcomeReason.upstream);
        expect(o.failure, UpstreamFailure.offline);
        expect(o.upstreamText, 'Remote desktop is offline');
        expect(h.portal.count(_orderRoute), 2);
      });
    });

    test('the reason found later updates the outcome shown', () {
      withHarness((h) {
        final c = _setUp(h);
        var notified = 0;
        c.addListener(() => notified++);
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Timeout'));
        h.flush();
        c.handle(const SessionEvent.closed(_peer));
        final shown = c.current!;
        expect(notified, 1);
        h.elapse(kExhaustedRecheckDelay);
        expect(c.current!.serial, shown.serial);
        expect(c.current!.reason, OutcomeReason.upstream);
        expect(c.current!.failure, UpstreamFailure.timeout);
        expect(notified, 2);
      });
    });

    test('acceleration switched on here moments ago: "wait and retry"', () {
      withHarness((h) {
        final c = _setUp(h);
        final m = c.machines;
        h.portal.json(
            'POST /api/orders/$_id/rd-hub', {'order_id': _id, 'on': true}, 202);
        m.setAcceleration(_id, true).ignore();
        h.flush();
        h.elapse(kRdHubSettlePollInterval);
        h.elapse(kRelayRegistrationDelay - const Duration(seconds: 10));
        final reads = h.portal.count(_orderRoute);
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Remote desktop is offline'));
        h.flush();
        c.handle(const SessionEvent.closed(_peer));
        expect(c.current!.reason, OutcomeReason.registering);
        // One read, no recheck.
        h.elapse(kExhaustedRecheckDelay);
        expect(h.portal.count(_orderRoute), reads + 1);
      });
    });

    test('... but not once the registration delay is over', () {
      withHarness((h) {
        final c = _setUp(h);
        final m = c.machines;
        h.portal.json(
            'POST /api/orders/$_id/rd-hub', {'order_id': _id, 'on': true}, 202);
        m.setAcceleration(_id, true).ignore();
        h.flush();
        h.elapse(kRdHubSettlePollInterval);
        h.elapse(kRelayRegistrationDelay);
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Remote desktop is offline'));
        h.flush();
        c.handle(const SessionEvent.closed(_peer));
        expect(c.current!.reason, OutcomeReason.checking);
        h.elapse(kExhaustedRecheckDelay);
        expect(c.current!.reason, OutcomeReason.upstream);
      });
    });

    test('...and traffic used up wins over "moments ago"', () {
      withHarness((h) {
        final c = _setUp(h);
        final m = c.machines;
        h.portal.json(
            'POST /api/orders/$_id/rd-hub', {'order_id': _id, 'on': true}, 202);
        m.setAcceleration(_id, true).ignore();
        h.flush();
        h.elapse(kRdHubSettlePollInterval);
        h.portal.json(_orderRoute, _exhausted());
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Reset by the peer'));
        h.flush();
        c.handle(const SessionEvent.closed(_peer));
        expect(c.current!.reason, OutcomeReason.trafficExhausted);
      });
    });

    test('the order no longer allows connecting', () {
      final cases = <Map<String, dynamic>, MachineStatus>{
        orderJson(onHold: true): MachineStatus.onHold,
        orderJson(moving: true): MachineStatus.moving,
        orderJson(reconfiguring: true, reinstalling: true, access: null):
            MachineStatus.reconfiguring,
        orderJson(rdHub: rdHubJson(on: false)): MachineStatus.accelerationOff,
        orderJson(rdHub: rdHubJson(settled: false)): MachineStatus.switchingOn,
        orderJson(state: 'ended', access: null, rdHub: null):
            MachineStatus.history,
      };
      cases.forEach((json, status) {
        withHarness((h) {
          final c = _setUp(h);
          h.portal.json(_orderRoute, json);
          c.sessionStarted(_peer, orderId: _id);
          c.handle(_error('Timeout'));
          h.flush();
          c.handle(const SessionEvent.closed(_peer));
          expect(c.current!.reason, OutcomeReason.orderBlocked,
              reason: status.name);
          expect(c.current!.blockedStatus, status);
          expect(h.portal.count(_orderRoute), 1);
        });
      });
    });

    test('the order has left the account', () {
      withHarness((h) {
        final c = _setUp(h);
        h.portal.on(_orderRoute, (_) => errorResponse(404, 'no_such_order'));
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Timeout'));
        h.flush();
        c.handle(const SessionEvent.closed(_peer));
        expect(c.current!.reason, OutcomeReason.orderGone);
      });
    });

    test('the portal cannot be reached: the reason could not be checked', () {
      withHarness((h) {
        final c = _setUp(h);
        h.portal.on(_orderRoute, networkDown);
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Timeout'));
        h.flush();
        c.handle(const SessionEvent.closed(_peer));
        expect(c.current!.reason, OutcomeReason.portalUnreachable);
        expect(c.current!.failure, UpstreamFailure.timeout);
        // The cached list stays usable for "try again".
        expect(c.machines.entry(_id)!.view.canConnect, isTrue);
      });
    });

    test('... also when only the second read fails', () {
      withHarness((h) {
        final c = _setUp(h);
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Timeout'));
        h.flush();
        h.portal.on(_orderRoute, gatewayDown);
        h.elapse(kExhaustedRecheckDelay);
        c.handle(const SessionEvent.closed(_peer));
        expect(c.current!.reason, OutcomeReason.portalUnreachable);
      });
    });

    test('a rejected password needs no reading (rule 3)', () {
      withHarness((h) {
        final c = _setUp(h);
        c.sessionStarted(_peer, orderId: _id);
        c.handle(const SessionEvent.error(_peer,
            type: 're-input-password',
            title: 'Wrong Password',
            text: 'Do you want to enter again?'));
        c.handle(const SessionEvent.closed(_peer));
        expect(c.current!.reason, OutcomeReason.wrongPassword);
        expect(c.current!.failure, UpstreamFailure.wrongPassword);
        expect(h.portal.count(_orderRoute), 0);
      });
    });

    test('typing the right password in upstream\'s box clears the error', () {
      withHarness((h) {
        final c = _setUp(h);
        c.sessionStarted(_peer, orderId: _id);
        c.handle(const SessionEvent.error(_peer,
            type: 're-input-password',
            title: 'Wrong Password',
            text: 'Do you want to enter again?'));
        c.handle(const SessionEvent.connected(_peer));
        expect(c.handle(const SessionEvent.closed(_peer)), isFalse);
      });
    });

    test('a device-code session has no order: RustDesk\'s reason at once', () {
      withHarness((h) {
        final c = _setUp(h);
        c.sessionStarted(_peer);
        c.handle(_error('ID does not exist'));
        expect(c.handle(const SessionEvent.closed(_peer)), isTrue);
        final o = c.current!;
        expect(o.isDeviceCode, isTrue);
        expect(o.reason, OutcomeReason.upstream);
        expect(o.failure, UpstreamFailure.idNotFound);
        h.elapse(kExhaustedRecheckDelay);
        expect(h.portal.count(_orderRoute), 0);
      });
    });

    test('a device-code session with a rejected password', () {
      withHarness((h) {
        final c = _setUp(h);
        c.sessionStarted(_peer);
        c.handle(const SessionEvent.error(_peer,
            type: 're-input-password',
            title: 'Wrong Password',
            text: 'Do you want to enter again?'));
        c.handle(const SessionEvent.closed(_peer));
        expect(c.current!.reason, OutcomeReason.upstream);
        expect(c.current!.failure, UpstreamFailure.wrongPassword);
      });
    });

    test('later errors update the text; the first error starts the clock', () {
      withHarness((h) {
        final c = _setUp(h);
        c.sessionStarted(_peer, orderId: _id);
        c.handle(_error('Reset by the peer'));
        h.flush();
        h.elapse(const Duration(seconds: 30));
        c.handle(_error('Failed to connect via relay server: io error'));
        h.flush();
        expect(h.portal.count(_orderRoute), 1);
        h.elapse(const Duration(seconds: 30));
        expect(h.portal.count(_orderRoute), 2);
        c.handle(const SessionEvent.closed(_peer));
        expect(c.current!.reason, OutcomeReason.upstream);
        expect(c.current!.failure, UpstreamFailure.relayUnreachable);
      });
    });
  });
}
