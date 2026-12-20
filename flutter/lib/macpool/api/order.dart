// Orders (machines): the portal's client API document, section 7.

import 'json.dart';
import 'payment.dart';

enum OrderState {
  /// Ordered, not paid. Not a machine.
  pendingPayment('pending_payment'),

  /// Paid, waiting for a machine: "queued".
  queued('queued'),

  /// The machine is being prepared: "provisioning".
  provisioning('provisioning'),

  /// In use.
  active('active'),

  /// Expired but in the grace period, still usable: suggest renewing.
  grace('grace'),

  /// Ended, cancelled, cancelled awaiting refund: hidden or in "history".
  ended('ended'),
  cancelled('cancelled'),
  refundPending('refund_pending'),

  other('');

  const OrderState(this.wire);
  final String wire;

  static OrderState fromWire(Object? value) =>
      enumFromWire(value, values, (s) => s.wire, other);

  /// Only these states have a machine, `access`, `presence` and `rd_hub`.
  bool get hasMachine => this == active || this == grace;
}

enum TermUnit {
  week('week'),
  month('month'),
  other('');

  const TermUnit(this.wire);
  final String wire;

  static TermUnit fromWire(Object? value) =>
      enumFromWire(value, values, (u) => u.wire, other);
}

enum HoldReason {
  machineUnenrolled('machine_unenrolled'),
  customerBanned('customer_banned'),
  reconfigureFailed('reconfigure_failed'),
  other('');

  const HoldReason(this.wire);
  final String wire;

  static HoldReason fromWire(Object? value) =>
      enumFromWire(value, values, (r) => r.wire, other);
}

enum PresenceState {
  online('online'),
  seen('seen'),
  maybeOffline('maybe_offline'),

  /// The documented value `unknown`.
  unknown('unknown'),

  /// A value this client does not know.
  other('');

  const PresenceState(this.wire);
  final String wire;

  static PresenceState fromWire(Object? value) =>
      enumFromWire(value, values, (s) => s.wire, other);
}

/// Why the acceleration switch cannot be used right now (switch greyed out).
enum RdHubRefusal {
  rdHubUnavailable('rd_hub_unavailable'),
  machineNotInService('machine_not_in_service'),
  orderOnHold('order_on_hold'),
  orderEnding('order_ending'),
  orderMoving('order_moving'),
  other('');

  const RdHubRefusal(this.wire);
  final String wire;

  static RdHubRefusal fromWire(Object? value) =>
      enumFromWire(value, values, (r) => r.wire, other);
}

/// One order (machine) from `GET /api/orders` or `GET /api/orders/{id}`.
class Order {
  const Order({
    required this.id,
    required this.plan,
    required this.planName,
    required this.state,
    required this.termUnit,
    required this.expiresAt,
    required this.graceEndsAt,
    required this.endsAt,
    required this.onHold,
    required this.holdReason,
    required this.reconfiguring,
    required this.reinstalling,
    required this.moving,
    required Access? access,
    required this.presence,
    required this.rdHub,
    required this.pendingPayment,
    required this.createdAt,
  }) : _access = access;

  final String id;

  /// Plan code; shown when the localized [planName] is missing.
  final String plan;
  final LocalizedText planName;
  final OrderState state;
  final TermUnit termUnit;

  /// End of the current term. Null before it starts.
  final DateTime? expiresAt;
  final DateTime? graceEndsAt;

  /// Set when support has scheduled this order to end; it cannot be renewed.
  final DateTime? endsAt;

  /// The machine is disabled until support deals with it. `access` may still
  /// be present, but the machine is cut off: [usableAccess] is null.
  final bool onHold;
  final HoldReason? holdReason;

  /// The machine is being reconfigured (both are true while reinstalling).
  /// `access` is null meanwhile, and new afterwards.
  final bool reconfiguring;
  final bool reinstalling;

  /// Support is moving the order to another account or machine (minutes).
  /// No action is possible meanwhile.
  final bool moving;

  /// `access` as sent. Kept private: while on hold the portal may still send
  /// it, but it must be neither used nor shown. Read [usableAccess].
  final Access? _access;

  /// Connection details the client may use and show, or null: when the
  /// order has no machine, is being moved, is on hold, is being reconfigured
  /// or reinstalled, or the portal sent no `access`. Never fall back to
  /// cached details when this is null.
  Access? get usableAccess {
    final access = _access;
    if (!state.hasMachine ||
        moving ||
        onHold ||
        reconfiguring ||
        reinstalling) {
      return null;
    }
    if (access == null || !access.canConnectWithRemote) return null;
    return access;
  }

  /// Null while on hold or reconfiguring.
  final Presence? presence;
  final RdHub? rdHub;
  final PendingPayment? pendingPayment;
  final DateTime createdAt;

  factory Order.fromJson(Object? value) {
    final json = asJsonMap(value, 'order');
    final holdReason = json['hold_reason'];
    final access = optMap(json, 'access');
    final presence = optMap(json, 'presence');
    final rdHub = optMap(json, 'rd_hub');
    final pending = optMap(json, 'pending_payment');
    return Order(
      id: reqId(json, 'id'),
      plan: reqString(json, 'plan'),
      // `plan_name` is an object whose two values may be null; a null object
      // is read as both values null.
      planName: LocalizedText.fromJson(json['plan_name']),
      state: OrderState.fromWire(json['state']),
      termUnit: TermUnit.fromWire(json['term_unit']),
      expiresAt: optTime(json, 'expires_at'),
      graceEndsAt: optTime(json, 'grace_ends_at'),
      endsAt: optTime(json, 'ends_at'),
      onHold: reqBool(json, 'on_hold'),
      holdReason: holdReason == null ? null : HoldReason.fromWire(holdReason),
      reconfiguring: reqBool(json, 'reconfiguring'),
      reinstalling: reqBool(json, 'reinstalling'),
      moving: reqBool(json, 'moving'),
      access: access == null ? null : Access.fromJson(access),
      presence: presence == null ? null : Presence.fromJson(presence),
      rdHub: rdHub == null ? null : RdHub.fromJson(rdHub),
      pendingPayment: pending == null ? null : PendingPayment.fromJson(pending),
      createdAt: reqTime(json, 'created_at'),
    );
  }

  static List<Order> listFromJson(Object? value) =>
      asJsonList(value, 'orders').map(Order.fromJson).toList(growable: false);

  @override
  String toString() => 'Order(id: $id, state: ${state.name})';
}

/// `{"zh": ..., "en": ...}`, both nullable.
class LocalizedText {
  const LocalizedText({this.zh, this.en});

  final String? zh;
  final String? en;

  /// The text for [zhFirst] or English, falling back to the other one, then
  /// to [fallback].
  String pick({required bool zhFirst, required String fallback}) =>
      (zhFirst ? (zh ?? en) : (en ?? zh)) ?? fallback;

  factory LocalizedText.fromJson(Object? value) {
    if (value == null) return const LocalizedText();
    final json = asJsonMap(value, 'plan_name');
    return LocalizedText(zh: optString(json, 'zh'), en: optString(json, 'en'));
  }

  @override
  String toString() => 'LocalizedText(zh: $zh, en: $en)';
}

/// Connection details (`access`). Keep the passwords in the system's secure
/// storage only, never in plain config files or logs.
class Access {
  const Access({
    required this.username,
    required this.password,
    required this.remotePassword,
    required this.rustdeskId,
    required this.uuDeviceCode,
  });

  // The portal sends either no `access` at all or all five fields as
  // non-empty strings. They are still read leniently, as nullable, so that
  // an odd value cannot make the whole order list unreadable;
  // [canConnectWithRemote] decides whether MacPool Remote may connect.

  /// macOS login account of the Mac.
  final String? username;
  final String? password;

  /// The permanent password, shared by MacPool Remote and UU.
  final String? remotePassword;

  /// Remote ID used by MacPool Remote.
  final String? rustdeskId;

  /// UU Remote device code.
  final String? uuDeviceCode;

  /// Whether [rustdeskId] and [remotePassword] are both non-empty.
  bool get canConnectWithRemote =>
      (rustdeskId?.isNotEmpty ?? false) &&
      (remotePassword?.isNotEmpty ?? false);

  factory Access.fromJson(Object? value) {
    final json = asJsonMap(value, 'access');
    return Access(
      username: optString(json, 'username'),
      password: optString(json, 'password'),
      remotePassword: optString(json, 'remote_password'),
      rustdeskId: optString(json, 'rustdesk_id'),
      uuDeviceCode: optString(json, 'uu_device_code'),
    );
  }

  @override
  String toString() => 'Access(rustdeskId: $rustdeskId, username: <redacted>, '
      'password: <redacted>, remotePassword: <redacted>)';
}

class Presence {
  const Presence({required this.state, required this.lastSeenAt});

  final PresenceState state;

  /// Nullable.
  final DateTime? lastSeenAt;

  factory Presence.fromJson(Object? value) {
    final json = asJsonMap(value, 'presence');
    return Presence(
      state: PresenceState.fromWire(json['state']),
      lastSeenAt: optTime(json, 'last_seen_at'),
    );
  }

  @override
  String toString() => 'Presence(${state.name}, lastSeenAt: $lastSeenAt)';
}

/// Remote desktop acceleration (`rd_hub`).
class RdHub {
  const RdHub({
    required this.available,
    required this.on,
    required this.eligible,
    required this.settled,
    required this.refusal,
    required this.giftGb,
    required this.traffic,
    required this.packs,
    this.packsOnSale,
    required this.currency,
  });

  /// Whether this site has a relay. When false there is no acceleration and
  /// no switch.
  final bool available;

  /// Switch position: whether this order should use the relay.
  final bool on;

  /// Whether the customer may switch it on. When false only support can;
  /// switching off is not limited by it.
  final bool eligible;

  /// Whether the Mac's RustDesk points where [on] says.
  final bool settled;

  /// Why the switch cannot be used now (switch greyed out). Nullable.
  final RdHubRefusal? refusal;

  /// GB given on first switch-on; 0 means none for this order. Nullable.
  final int? giftGb;

  /// Null: never switched on, or this site does not meter traffic.
  final RdTraffic? traffic;

  /// Traffic packs this order can buy now, smallest first. Empty: none on
  /// sale, or none can be bought now (acceleration off, grace period, ...).
  /// Ordering uses only these.
  final List<RdPack> packs;

  /// `packs_on_sale`: the packs on sale at this site, whether or not this
  /// order can buy now (also listed while acceleration is off or in the
  /// grace period). Empty: none on sale, or the site does not meter traffic.
  /// Only for telling, before switching on, whether packs can be bought
  /// afterwards and at what price; never for ordering. Null when the portal
  /// did not send the field (an older portal).
  final List<RdPack>? packsOnSale;

  /// Currency of the [packs] and [packsOnSale] prices. Never null from the portal; read
  /// leniently as nullable so an odd value cannot hide the whole order.
  final String? currency;

  factory RdHub.fromJson(Object? value) {
    final json = asJsonMap(value, 'rd_hub');
    final refusal = json['refusal'];
    final traffic = optMap(json, 'traffic');
    final onSale = json['packs_on_sale'];
    return RdHub(
      available: reqBool(json, 'available'),
      on: reqBool(json, 'on'),
      eligible: reqBool(json, 'eligible'),
      settled: reqBool(json, 'settled'),
      refusal: refusal == null ? null : RdHubRefusal.fromWire(refusal),
      giftGb: optInt(json, 'gift_gb'),
      traffic: traffic == null ? null : RdTraffic.fromJson(traffic),
      packs: asJsonList(json['packs'], '"packs"')
          .map(RdPack.fromJson)
          .toList(growable: false),
      packsOnSale: onSale == null
          ? null
          : asJsonList(onSale, '"packs_on_sale"')
              .map(RdPack.fromJson)
              .toList(growable: false),
      currency: optString(json, 'currency'),
    );
  }

  @override
  String toString() =>
      'RdHub(available: $available, on: $on, settled: $settled)';
}

/// Traffic counters. Show them as they are: do not convert or estimate.
class RdTraffic {
  const RdTraffic({
    required this.totalBytes,
    required this.giftBytes,
    required this.usedBytes,
    required this.remainingBytes,
    required this.exhausted,
    required this.asOf,
  });

  /// Everything ever received (gift, bought, added by support).
  final int totalBytes;
  final int giftBytes;
  final int usedBytes;
  final int remainingBytes;

  /// Used up: the relay no longer lets this machine through.
  final bool exhausted;

  /// When these numbers were taken. Nullable.
  final DateTime? asOf;

  factory RdTraffic.fromJson(Object? value) {
    final json = asJsonMap(value, 'traffic');
    return RdTraffic(
      totalBytes: reqInt(json, 'total_bytes'),
      giftBytes: reqInt(json, 'gift_bytes'),
      usedBytes: reqInt(json, 'used_bytes'),
      remainingBytes: reqInt(json, 'remaining_bytes'),
      exhausted: reqBool(json, 'exhausted'),
      asOf: optTime(json, 'as_of'),
    );
  }

  @override
  String toString() => 'RdTraffic(used: $usedBytes, total: $totalBytes, '
      'exhausted: $exhausted)';
}

class RdPack {
  const RdPack({required this.gb, required this.cents});

  final int gb;
  final int cents;

  factory RdPack.fromJson(Object? value) {
    final json = asJsonMap(value, 'pack');
    return RdPack(gb: reqInt(json, 'gb'), cents: reqInt(json, 'cents'));
  }

  @override
  String toString() => 'RdPack($gb GB, $cents cents)';
}

/// `POST /api/orders/{id}/rd-hub` (202).
class RdHubToggle {
  const RdHubToggle({required this.orderId, required this.on});

  final String orderId;
  final bool on;

  factory RdHubToggle.fromJson(Object? value) {
    final json = asJsonMap(value, 'rd-hub');
    return RdHubToggle(
      orderId: reqId(json, 'order_id'),
      on: reqBool(json, 'on'),
    );
  }

  @override
  String toString() => 'RdHubToggle(orderId: $orderId, on: $on)';
}
