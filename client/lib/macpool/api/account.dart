import 'json.dart';

enum PortalLocale {
  zh('zh'),
  en('en'),
  other('');

  const PortalLocale(this.wire);
  final String wire;

  static PortalLocale fromWire(Object? value) =>
      enumFromWire(value, values, (l) => l.wire, other);
}

/// `GET /api/me`: only the fields the spec lets the client rely on.
class Account {
  const Account({
    required this.email,
    required this.displayName,
    required this.locale,
    required this.unread,
    required this.emailVerified,
    required this.suspended,
  });

  final String email;

  /// Nullable. Shown instead of [email] when present.
  final String? displayName;

  /// The language the customer chose in the portal.
  final PortalLocale locale;

  /// Number of unread notifications.
  final int unread;

  /// Unverified accounts can sign in and look, but cannot order.
  final bool emailVerified;

  /// Non-null when the account is suspended: it can sign in and look, its
  /// orders are on hold, and actions fail with `account_suspended`.
  final Suspension? suspended;

  String get shownName => displayName ?? email;

  factory Account.fromJson(Object? value) {
    final json = asJsonMap(value, 'me');
    final suspended = optMap(json, 'suspended');
    return Account(
      email: reqString(json, 'email'),
      displayName: optString(json, 'display_name'),
      locale: PortalLocale.fromWire(json['locale']),
      unread: reqInt(json, 'unread'),
      emailVerified: reqBool(json, 'email_verified'),
      suspended: suspended == null ? null : Suspension.fromJson(suspended),
    );
  }

  @override
  String toString() =>
      'Account(unread: $unread, suspended: ${suspended != null})';
}

class Suspension {
  const Suspension({required this.reason, required this.since});

  /// Nullable.
  final String? reason;

  /// SPEC-QUESTION: section 4 marks only `reason` as nullable; `since` is
  /// read as nullable too, since it is display-only and a missing value
  /// should not make the whole account unreadable.
  final DateTime? since;

  factory Suspension.fromJson(Object? value) {
    final json = asJsonMap(value, 'suspended');
    return Suspension(
      reason: optString(json, 'reason'),
      since: optTime(json, 'since'),
    );
  }

  @override
  String toString() => 'Suspension(since: $since)';
}

/// The `notice` of `GET /api/status`: one plain-text announcement without an
/// id. To remember "dismissed", key on the text.
class Notice {
  const Notice({
    required this.active,
    required this.messageZh,
    required this.messageEn,
  });

  final bool active;
  final String messageZh;
  final String messageEn;

  String messageFor(PortalLocale locale) =>
      locale == PortalLocale.zh ? messageZh : messageEn;

  factory Notice.fromJson(Object? value) {
    final json = asJsonMap(value, 'notice');
    return Notice(
      active: reqBool(json, 'active'),
      messageZh: reqString(json, 'message_zh'),
      messageEn: reqString(json, 'message_en'),
    );
  }

  /// Reads `notice` from the whole `/api/status` body. Returns null when
  /// there is no notice or it is not active. Other fields of the body are
  /// not part of the client contract and are ignored.
  static Notice? fromStatusJson(Object? value) {
    final json = asJsonMap(value, 'status');
    final raw = optMap(json, 'notice');
    if (raw == null) return null;
    final notice = Notice.fromJson(raw);
    // SPEC-QUESTION: section 4 only shows `active: true`. A notice with
    // `active: false` is treated as no notice.
    return notice.active ? notice : null;
  }

  @override
  String toString() => 'Notice(active: $active)';
}
