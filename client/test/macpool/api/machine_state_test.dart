import 'package:flutter_hbb/macpool/api/machine_state.dart';
import 'package:flutter_hbb/macpool/api/order.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

class _Case {
  const _Case(this.name, this.order, this.expected);
  final String name;
  final Map<String, dynamic> order;
  final MachineView expected;
}

void main() {
  const uuAndRd = OtherTools.uuAndRustDesk;
  const uu = OtherTools.uuOnly;

  final cases = <_Case>[
    // Order states.
    _Case(
        'pending_payment is not a machine',
        orderJson(state: 'pending_payment'),
        const MachineView(MachineStatus.notAMachine)),
    _Case('queued', orderJson(state: 'queued', access: null, rdHub: null),
        const MachineView(MachineStatus.queued)),
    _Case(
        'provisioning',
        orderJson(state: 'provisioning', access: null, rdHub: null),
        const MachineView(MachineStatus.provisioning)),
    for (final s in ['ended', 'cancelled', 'refund_pending'])
      _Case('$s goes to history', orderJson(state: s, access: null),
          const MachineView(MachineStatus.history)),
    _Case('unknown order state', orderJson(state: 'some_future_state'),
        const MachineView(MachineStatus.unknownState)),
    _Case(
        'grace behaves like active',
        orderJson(state: 'grace'),
        const MachineView(MachineStatus.canConnect,
            showToggle: true, toggleEnabled: true)),

    // "Cannot connect for now", checked in this order before rd_hub: no
    // connection and no other tools.
    _Case('moving', orderJson(moving: true, access: null),
        const MachineView(MachineStatus.moving)),
    _Case(
        'on hold, access still sent',
        orderJson(onHold: true, holdReason: 'customer_banned'),
        const MachineView(MachineStatus.onHold)),
    _Case(
        'moving wins over on hold and reconfiguring',
        orderJson(moving: true, onHold: true, reconfiguring: true),
        const MachineView(MachineStatus.moving)),
    _Case(
        'on hold wins over reconfiguring',
        orderJson(onHold: true, reconfiguring: true, access: null),
        const MachineView(MachineStatus.onHold)),
    _Case(
        'on hold wins over rd_hub',
        orderJson(onHold: true, rdHub: rdHubJson(on: false)),
        const MachineView(MachineStatus.onHold)),
    _Case('reconfiguring', orderJson(reconfiguring: true, access: null),
        const MachineView(MachineStatus.reconfiguring)),
    _Case(
        'reinstalling',
        orderJson(reconfiguring: true, reinstalling: true, access: null),
        const MachineView(MachineStatus.reconfiguring)),
    _Case('access null means do not connect', orderJson(access: null),
        const MachineView(MachineStatus.noAccess)),
    _Case(
        'access without remote password means do not connect',
        orderJson(access: {...accessJson(), 'remote_password': null}),
        const MachineView(MachineStatus.noAccess)),

    // Table row 1: rd_hub null, or available false.
    _Case('row 1: rd_hub null', orderJson(rdHub: null),
        const MachineView(MachineStatus.noAcceleration, otherTools: uuAndRd)),
    _Case(
        'row 1: available false',
        orderJson(rdHub: rdHubJson(available: false, on: false)),
        const MachineView(MachineStatus.noAcceleration, otherTools: uuAndRd)),

    // Row 2: on false (settled).
    _Case(
        'row 2: on false',
        orderJson(rdHub: rdHubJson(on: false, settled: true, traffic: null)),
        const MachineView(MachineStatus.accelerationOff,
            otherTools: uuAndRd, showToggle: true, toggleEnabled: true)),
    _Case(
        'row 2: on false, not eligible: switch shown but greyed',
        orderJson(
            rdHub: rdHubJson(
                on: false, settled: true, eligible: false, traffic: null)),
        const MachineView(MachineStatus.accelerationOff,
            otherTools: uuAndRd, showToggle: true, toggleEnabled: false)),
    _Case(
        'row 2: on false with a refusal: switch greyed',
        orderJson(
            rdHub:
                rdHubJson(on: false, settled: true, refusal: 'order_ending')),
        const MachineView(MachineStatus.accelerationOff,
            otherTools: uuAndRd, showToggle: true, toggleEnabled: false)),

    // Row 3: on true, settled false.
    _Case(
        'row 3: switching on',
        orderJson(rdHub: rdHubJson(on: true, settled: false, traffic: null)),
        const MachineView(MachineStatus.switchingOn,
            otherTools: uu, showToggle: true, toggleEnabled: true)),

    // Row 4: on, settled, traffic null or not used up.
    _Case(
        'row 4: traffic not used up',
        orderJson(),
        const MachineView(MachineStatus.canConnect,
            showToggle: true, toggleEnabled: true)),
    _Case(
        'row 4: traffic null (unmetered site)',
        orderJson(rdHub: rdHubJson(traffic: null)),
        const MachineView(MachineStatus.canConnect,
            showToggle: true, toggleEnabled: true)),
    _Case(
        'row 4: on, not eligible: switching off is still allowed',
        orderJson(rdHub: rdHubJson(eligible: false)),
        const MachineView(MachineStatus.canConnect,
            showToggle: true, toggleEnabled: true)),

    // Row 5: on, settled, exhausted.
    _Case(
        'row 5: exhausted with packs',
        orderJson(rdHub: rdHubJson(traffic: trafficJson(exhausted: true))),
        const MachineView(MachineStatus.trafficExhausted,
            otherTools: uu,
            showToggle: true,
            toggleEnabled: true,
            offerPacks: true)),
    _Case(
        'row 5: exhausted without packs',
        orderJson(
            rdHub: rdHubJson(
                traffic: trafficJson(exhausted: true), packs: const [])),
        const MachineView(MachineStatus.trafficExhausted,
            otherTools: uu, showToggle: true, toggleEnabled: true)),

    // Row 6: on false, settled false.
    _Case(
        'row 6: switching back to the public server',
        orderJson(rdHub: rdHubJson(on: false, settled: false)),
        const MachineView(MachineStatus.switchingOff,
            otherTools: uu, showToggle: true, toggleEnabled: true)),

    // Note 1: settled true is enough, even though the relay registration
    // may take another few minutes.
    _Case(
        'note 1: settled means can connect right away',
        orderJson(),
        const MachineView(MachineStatus.canConnect,
            showToggle: true, toggleEnabled: true)),

    // Note 2: the function trusts `exhausted`, even if the relay has
    // already cut the machine off and the portal has not noticed yet.
    _Case(
        'note 2: exhausted false with all bytes used still says can connect',
        orderJson(
            rdHub: rdHubJson(
                traffic:
                    trafficJson(total: 1000, used: 1000, exhausted: false))),
        const MachineView(MachineStatus.canConnect,
            showToggle: true, toggleEnabled: true)),

    // Note 3: on with total 0 counts as exhausted, even if `exhausted` were
    // false.
    _Case(
        'note 3: total 0 is exhausted',
        orderJson(
            rdHub: rdHubJson(
                giftGb: 0,
                traffic: trafficJson(total: 0, used: 0, exhausted: false))),
        const MachineView(MachineStatus.trafficExhausted,
            otherTools: uu,
            showToggle: true,
            toggleEnabled: true,
            offerPacks: true)),
  ];

  group('machineViewOf', () {
    for (final c in cases) {
      test(c.name, () {
        expect(machineViewOf(Order.fromJson(c.order)), c.expected);
      });
    }
  });

  test('canConnect getter matches the status', () {
    expect(machineViewOf(Order.fromJson(orderJson())).canConnect, isTrue);
    expect(machineViewOf(Order.fromJson(orderJson(rdHub: null))).canConnect,
        isFalse);
  });
}
