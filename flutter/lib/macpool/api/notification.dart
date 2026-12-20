import 'auth.dart';
import 'json.dart';

/// Notification kinds the first version shows natively. Every other kind is
/// [other]: show "You have a new notification, view it on the web" and open
/// `/notifications`.
enum NotificationKind {
  /// Acceleration switched on. data: `order_id`, `by`, `gift_gb`.
  rdHubOn('rd_hub_on'),

  /// Acceleration switched off by support. data: `order_id`, `by`.
  rdHubOff('rd_hub_off'),

  /// 80% of the traffic used. data: `order_id`, `used_bytes`, `total_bytes`.
  rdTrafficLow('rd_traffic_low'),

  /// Traffic used up, disconnected. data as [rdTrafficLow].
  rdTrafficOut('rd_traffic_out'),

  /// Traffic added. data: `order_id`, `bytes`, `by`.
  rdTrafficAdded('rd_traffic_added'),

  /// Machine delivered, ready to connect. data: `order_id`.
  orderDelivered('order_delivered'),

  /// About to expire. data: `order_id`, `expires_at`.
  orderExpiring('order_expiring'),

  /// Expired, in grace period. data: `order_id`.
  orderInGrace('order_in_grace'),

  /// Ended. data: `order_id`.
  orderEnded('order_ended'),

  /// Connection details changed: re-read the order. data: `order_id`.
  machineReconfigured('machine_reconfigured'),
  machineReinstalled('machine_reinstalled'),
  passwordReset('password_reset'),

  /// A device signed in to MacPool Remote. data: `device_name`, `platform`,
  /// `version`.
  clientSignedIn('client_signed_in'),

  other('');

  const NotificationKind(this.wire);
  final String wire;

  static NotificationKind fromWire(Object? value) =>
      enumFromWire(value, values, (k) => k.wire, other);

  /// Kinds that mean "connection details changed, re-read the order".
  bool get invalidatesAccess =>
      this == machineReconfigured ||
      this == machineReinstalled ||
      this == passwordReset;
}

/// Who caused a notification (`data.by`).
enum NotificationActor {
  customer('customer'),
  operator('operator'),
  purchase('purchase'),
  other('');

  const NotificationActor(this.wire);
  final String wire;

  static NotificationActor fromWire(Object? value) =>
      enumFromWire(value, values, (a) => a.wire, other);
}

/// One entry of `GET /api/notifications`.
///
/// [data] is kept raw; the typed getters return null when a field is absent
/// or has an unexpected type, so an odd `data` never fails the whole list.
class PortalNotification {
  const PortalNotification({
    required this.id,
    required this.kind,
    required this.rawKind,
    required this.data,
    required this.createdAt,
    required this.read,
  });

  final int id;
  final NotificationKind kind;

  /// The kind as sent, including kinds this client does not know.
  final String? rawKind;
  final Map<String, dynamic> data;
  final DateTime createdAt;
  final bool read;

  String? get orderId {
    final v = data['order_id'];
    if (v is String) return v;
    if (v is int) return v.toString();
    return null;
  }

  NotificationActor? get by =>
      data['by'] == null ? null : NotificationActor.fromWire(data['by']);

  /// [NotificationKind.rdHubOn]: GB given this time; 0 means none for this
  /// machine; null when not given.
  int? get giftGb => _int('gift_gb');
  int? get usedBytes => _int('used_bytes');
  int? get totalBytes => _int('total_bytes');

  /// [NotificationKind.rdTrafficAdded]: bytes added.
  int? get bytes => _int('bytes');

  DateTime? get expiresAt {
    final v = data['expires_at'];
    return v is String ? DateTime.tryParse(v)?.toUtc() : null;
  }

  String? get deviceName => _string('device_name');
  ClientPlatform? get platform => data['platform'] == null
      ? null
      : ClientPlatform.fromWire(data['platform']);
  String? get version => _string('version');

  int? _int(String key) {
    try {
      return optInt(data, key);
    } on FormatException {
      return null;
    }
  }

  String? _string(String key) {
    final v = data[key];
    return v is String ? v : null;
  }

  factory PortalNotification.fromJson(Object? value) {
    final json = asJsonMap(value, 'notification');
    final rawData = json['data'];
    return PortalNotification(
      id: reqInt(json, 'id'),
      kind: NotificationKind.fromWire(json['kind']),
      rawKind: json['kind'] is String ? json['kind'] as String : null,
      data: Map.unmodifiable(rawData is Map
          ? asJsonMap(rawData, 'data')
          : const <String, dynamic>{}),
      createdAt: reqTime(json, 'created_at'),
      read: reqBool(json, 'read'),
    );
  }

  static List<PortalNotification> listFromJson(Object? value) =>
      asJsonList(value, 'notifications')
          .map(PortalNotification.fromJson)
          .toList(growable: false);

  @override
  String toString() =>
      'PortalNotification(id: $id, kind: ${rawKind ?? kind.name}, read: $read)';
}
