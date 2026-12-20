// Turns API models back into the wire shape, so that cached data is read
// with the API layer's own parsers (and its rules, e.g. Order.usableAccess)
// when it is loaded again.

import 'package:flutter_hbb/macpool/api/api.dart';

String? _time(DateTime? t) => t?.toUtc().toIso8601String();

/// [order] in the shape of `GET /api/orders`, always with `access: null`.
/// Connection details are stored separately, in the secret store (see
/// [accessToJson]).
Map<String, Object?> orderToCacheJson(Order order) => {
      'id': order.id,
      'plan': order.plan,
      'plan_name': {'zh': order.planName.zh, 'en': order.planName.en},
      'state': order.state.wire,
      'term_unit': order.termUnit.wire,
      'expires_at': _time(order.expiresAt),
      'grace_ends_at': _time(order.graceEndsAt),
      'ends_at': _time(order.endsAt),
      'on_hold': order.onHold,
      'hold_reason': order.holdReason?.wire,
      'reconfiguring': order.reconfiguring,
      'reinstalling': order.reinstalling,
      'moving': order.moving,
      'access': null,
      'presence': order.presence == null
          ? null
          : {
              'state': order.presence!.state.wire,
              'last_seen_at': _time(order.presence!.lastSeenAt),
            },
      'rd_hub': order.rdHub == null ? null : _rdHubToJson(order.rdHub!),
      'pending_payment': order.pendingPayment == null
          ? null
          : _pendingToJson(order.pendingPayment!),
      'created_at': _time(order.createdAt),
    };

Map<String, Object?> _rdHubToJson(RdHub hub) => {
      'available': hub.available,
      'on': hub.on,
      'eligible': hub.eligible,
      'settled': hub.settled,
      'refusal': hub.refusal?.wire,
      'gift_gb': hub.giftGb,
      'traffic': hub.traffic == null
          ? null
          : {
              'total_bytes': hub.traffic!.totalBytes,
              'gift_bytes': hub.traffic!.giftBytes,
              'used_bytes': hub.traffic!.usedBytes,
              'remaining_bytes': hub.traffic!.remainingBytes,
              'exhausted': hub.traffic!.exhausted,
              'as_of': _time(hub.traffic!.asOf),
            },
      'packs': [
        for (final p in hub.packs) {'gb': p.gb, 'cents': p.cents},
      ],
      // Left out when the portal did not send it, so that it reads back as
      // absent.
      if (hub.packsOnSale != null)
        'packs_on_sale': [
          for (final p in hub.packsOnSale!) {'gb': p.gb, 'cents': p.cents},
        ],
      'currency': hub.currency,
    };

Map<String, Object?> _pendingToJson(PendingPayment p) => {
      'id': p.id,
      'url': p.url,
      'purpose': p.purpose,
      'amount_cents': p.amountCents,
      'currency': p.currency,
      'rd_bytes': p.rdBytes,
      if (p.method != null) 'method': p.method!.wire,
      'charge_amount_cents': p.chargeAmountCents,
      'charge_currency': p.chargeCurrency,
    };

/// Secret: store only in a [SecretStore].
Map<String, Object?> accessToJson(Access a) => {
      'username': a.username,
      'password': a.password,
      'remote_password': a.remotePassword,
      'rustdesk_id': a.rustdeskId,
      'uu_device_code': a.uuDeviceCode,
    };

/// [account] in the shape of `GET /api/me` (only the promised fields).
Map<String, Object?> accountToJson(Account account) => {
      'email': account.email,
      'display_name': account.displayName,
      'locale': account.locale.wire,
      'unread': account.unread,
      'email_verified': account.emailVerified,
      'suspended': account.suspended == null
          ? null
          : {
              'reason': account.suspended!.reason,
              'since': _time(account.suspended!.since),
            },
    };

/// [config] in the shape of `GET /api/client/config`.
Map<String, Object?> configToJson(ClientConfig config) => {
      'minimum_version': config.minimumVersion,
      'latest_version': config.latestVersion,
      'download_url': config.downloadUrl,
      'tool_downloads': config.toolDownloads,
    };
