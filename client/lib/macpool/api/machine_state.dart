import 'order.dart';

/// What the client may do with one order, per the spec's table "how a
/// machine is shown in MacPool Remote" (section 7.3) and the order states of
/// section 7.1.
enum MachineStatus {
  /// `pending_payment`: not a machine; do not list it.
  notAMachine,

  /// `queued`: show "queued".
  queued,

  /// `provisioning`: show "being prepared".
  provisioning,

  /// `ended`, `cancelled`, `refund_pending`: hide or show under "history".
  history,

  /// An order state this client does not know: generic text, no actions.
  unknownState,

  /// Support is moving the order: no action possible.
  moving,

  /// The machine is disabled until support deals with it.
  onHold,

  /// Reconfiguring or reinstalling: no connection details meanwhile.
  reconfiguring,

  /// `access` is null (or lacks the remote ID / password) for any other
  /// reason. Do not connect, and never use cached details.
  noAccess,

  /// `rd_hub` is null or not available: MacPool Remote cannot connect;
  /// offer "connect with other tools".
  noAcceleration,

  /// `on` false and settled: MacPool Remote cannot connect. The switch goes
  /// at the top, "connect with other tools" (UU and official RustDesk)
  /// below.
  accelerationOff,

  /// `on` true, not settled: "switching to the accelerated route". The Mac
  /// may still be on the public server.
  switchingOn,

  /// `on` false, not settled: switching back to the public server. Neither
  /// RustDesk can connect; only UU works.
  switchingOff,

  /// `on` and settled, traffic unmetered or not used up: MacPool Remote can
  /// connect.
  canConnect,

  /// `on` and settled, traffic used up (or total 0): MacPool Remote cannot
  /// connect. Offer packs at the top if there are any; "other tools" shows
  /// UU only.
  trafficExhausted,
}

/// Which rows the "connect with other tools" block shows.
enum OtherTools {
  none,
  uuOnly,
  uuAndRustDesk,
}

/// The result of [machineViewOf].
class MachineView {
  const MachineView(
    this.status, {
    this.otherTools = OtherTools.none,
    this.showToggle = false,
    this.toggleEnabled = false,
    this.offerPacks = false,
  });

  final MachineStatus status;
  final OtherTools otherTools;

  /// Whether to show the acceleration switch.
  final bool showToggle;

  /// Whether the switch can be flipped now: false (greyed out) while
  /// `refusal` is set, and for switching on when not `eligible`.
  final bool toggleEnabled;

  /// Whether to show buying traffic at the top (exhausted, packs for sale).
  final bool offerPacks;

  bool get canConnect => status == MachineStatus.canConnect;

  @override
  bool operator ==(Object other) =>
      other is MachineView &&
      other.status == status &&
      other.otherTools == otherTools &&
      other.showToggle == showToggle &&
      other.toggleEnabled == toggleEnabled &&
      other.offerPacks == offerPacks;

  @override
  int get hashCode =>
      Object.hash(status, otherTools, showToggle, toggleEnabled, offerPacks);

  @override
  String toString() => 'MachineView(${status.name}, ${otherTools.name}, '
      'toggle: $showToggle/$toggleEnabled, packs: $offerPacks)';
}

/// Maps an order to what the client may show and do. Pure: depends only on
/// [order].
///
/// The spec's notes on this table:
/// 1. `settled` turning true means the switch script ran on the Mac, not that
///    RustDesk is registered on the relay yet (1 to 3 more minutes). This
///    function still says [MachineStatus.canConnect]; a failure within
///    `kRelayRegistrationDelay` (intervals.dart) should say "wait and retry".
/// 2. When traffic runs out the relay disconnects at once, but `exhausted`
///    may stay false for a minute or two. This function trusts the field;
///    after a connection failure, re-read the order (see
///    `kExhaustedRecheckDelay`).
/// 3. `on` with `traffic.total_bytes` 0 (a weekly order just switched on)
///    counts as exhausted: traffic must be bought first.
MachineView machineViewOf(Order order) {
  switch (order.state) {
    case OrderState.pendingPayment:
      return const MachineView(MachineStatus.notAMachine);
    case OrderState.queued:
      return const MachineView(MachineStatus.queued);
    case OrderState.provisioning:
      return const MachineView(MachineStatus.provisioning);
    case OrderState.ended:
    case OrderState.cancelled:
    case OrderState.refundPending:
      return const MachineView(MachineStatus.history);
    case OrderState.other:
      return const MachineView(MachineStatus.unknownState);
    case OrderState.active:
    case OrderState.grace:
      break;
  }

  // SPEC-QUESTION: the table in 7.3 does not cover `moving`, `on_hold` or
  // `reconfiguring`. The conservative reading: no connection and no other
  // tools while any of them is set (7.1: "no action possible" while moving,
  // "machine disabled" while on hold, `access` null while reconfiguring).
  if (order.moving) return const MachineView(MachineStatus.moving);
  if (order.onHold) return const MachineView(MachineStatus.onHold);
  if (order.reconfiguring || order.reinstalling) {
    return const MachineView(MachineStatus.reconfiguring);
  }
  // SPEC-QUESTION: 7.2 only says "do not connect when `access` is null".
  // Missing `rustdesk_id` or `remote_password` inside `access` is treated
  // the same way.
  final access = order.access;
  if (access == null || !access.canConnectWithRemote) {
    return const MachineView(MachineStatus.noAccess);
  }

  final hub = order.rdHub;
  if (hub == null || !hub.available) {
    // SPEC-QUESTION: the row says only "connect with other tools". Without
    // a relay the Mac stays on the public server, so both rows are shown.
    return const MachineView(
      MachineStatus.noAcceleration,
      otherTools: OtherTools.uuAndRustDesk,
    );
  }

  // A refusal greys the switch out. `eligible` only limits switching on.
  final enabled = hub.refusal == null && (hub.on || hub.eligible);
  if (!hub.on) {
    return MachineView(
      hub.settled ? MachineStatus.accelerationOff : MachineStatus.switchingOff,
      otherTools: hub.settled ? OtherTools.uuAndRustDesk : OtherTools.uuOnly,
      showToggle: true,
      toggleEnabled: enabled,
    );
  }
  if (!hub.settled) {
    // SPEC-QUESTION: the row does not say which other tools to offer. The
    // Mac may or may not have left the public server yet, so only UU, which
    // works either way, is shown.
    return MachineView(
      MachineStatus.switchingOn,
      otherTools: OtherTools.uuOnly,
      showToggle: true,
      toggleEnabled: enabled,
    );
  }

  final traffic = hub.traffic;
  // traffic == null with on && settled: this site does not meter traffic.
  final exhausted =
      traffic != null && (traffic.exhausted || traffic.totalBytes <= 0);
  if (exhausted) {
    return MachineView(
      MachineStatus.trafficExhausted,
      otherTools: OtherTools.uuOnly,
      showToggle: true,
      toggleEnabled: enabled,
      offerPacks: hub.packs.isNotEmpty,
    );
  }
  return MachineView(
    MachineStatus.canConnect,
    showToggle: true,
    toggleEnabled: enabled,
  );
}
