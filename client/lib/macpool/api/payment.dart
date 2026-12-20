// Payments: the portal's client API document, section 5.

import 'json.dart';

enum PaymentState {
  /// Not paid yet, or being paid (also after a cancel or a declined card):
  /// "payment not completed", action "continue": reopen [Payment.url].
  pending('pending'),

  /// Paid; the traffic has been added.
  confirmed('confirmed'),

  /// Expired, a late payment failed, or replaced by a newer one: "this
  /// payment did not succeed or has expired", action: buy again.
  failed('failed'),

  other('');

  const PaymentState(this.wire);
  final String wire;

  static PaymentState fromWire(Object? value) =>
      enumFromWire(value, values, (s) => s.wire, other);
}

enum PaymentMethod {
  card('card'),
  alipay('alipay'),

  /// Unknown value. Never sent.
  other('');

  const PaymentMethod(this.wire);
  final String wire;

  static PaymentMethod fromWire(Object? value) =>
      enumFromWire(value, values, (m) => m.wire, other);
}

/// `GET /api/payments/{id}`.
class Payment {
  const Payment({
    required this.id,
    required this.orderId,
    required this.purpose,
    required this.state,
    required this.amountCents,
    required this.currency,
    required this.method,
    required this.chargeAmountCents,
    required this.chargeCurrency,
    required this.url,
    required this.rdBytes,
    required this.createdAt,
    required this.confirmedAt,
  });

  final String id;

  /// Never null from the portal; read leniently as nullable.
  final String? orderId;

  /// Raw purpose, e.g. `rd_traffic`. Kept as a string: only one value is
  /// documented, and it is not among the documented enums.
  final String purpose;
  final PaymentState state;
  final int amountCents;
  final String currency;
  final PaymentMethod method;

  /// With Alipay: the amount actually charged in CNY. Otherwise null.
  final int? chargeAmountCents;
  final String? chargeCurrency;

  /// Checkout page, only while [state] is pending. Open it in the system
  /// browser, never embedded.
  final String? url;

  /// Traffic bought, in bytes.
  final int? rdBytes;
  final DateTime createdAt;
  final DateTime? confirmedAt;

  factory Payment.fromJson(Object? value) {
    final json = asJsonMap(value, 'payment');
    return Payment(
      id: reqId(json, 'id'),
      orderId: json['order_id'] == null ? null : reqId(json, 'order_id'),
      purpose: reqString(json, 'purpose'),
      state: PaymentState.fromWire(json['state']),
      amountCents: reqInt(json, 'amount_cents'),
      currency: reqString(json, 'currency'),
      method: PaymentMethod.fromWire(json['method']),
      chargeAmountCents: optInt(json, 'charge_amount_cents'),
      chargeCurrency: optString(json, 'charge_currency'),
      url: optString(json, 'url'),
      rdBytes: optInt(json, 'rd_bytes'),
      createdAt: reqTime(json, 'created_at'),
      confirmedAt: optTime(json, 'confirmed_at'),
    );
  }

  @override
  String toString() => 'Payment(id: $id, state: ${state.name})';
}

/// `pending_payment` of an order: the order's latest unpaid payment. Lets
/// the client find an unfinished payment again after a restart.
class PendingPayment {
  const PendingPayment({
    required this.id,
    required this.url,
    required this.purpose,
    required this.amountCents,
    required this.currency,
    required this.rdBytes,
    this.method,
    this.chargeAmountCents,
    this.chargeCurrency,
  });

  // Exactly these nine fields are promised. `url` is nullable; `rd_bytes` is
  // never null from the portal but read leniently as nullable. For the
  // current state, read the payment.
  final String id;
  final String? url;
  final String purpose;
  final int amountCents;
  final String currency;
  final int? rdBytes;

  /// `card` or `alipay`. Null when the portal did not send it (an older
  /// portal); then read the payment to know.
  final PaymentMethod? method;

  /// With Alipay: the amount actually charged, as [Payment.chargeAmountCents]
  /// and [Payment.chargeCurrency]. Otherwise null.
  final int? chargeAmountCents;
  final String? chargeCurrency;

  factory PendingPayment.fromJson(Object? value) {
    final json = asJsonMap(value, 'pending_payment');
    return PendingPayment(
      id: reqId(json, 'id'),
      url: optString(json, 'url'),
      purpose: reqString(json, 'purpose'),
      amountCents: reqInt(json, 'amount_cents'),
      currency: reqString(json, 'currency'),
      rdBytes: optInt(json, 'rd_bytes'),
      method: json['method'] == null
          ? null
          : PaymentMethod.fromWire(json['method']),
      chargeAmountCents: optInt(json, 'charge_amount_cents'),
      chargeCurrency: optString(json, 'charge_currency'),
    );
  }

  @override
  String toString() => 'PendingPayment(id: $id)';
}

/// `POST /api/orders/{id}/rd-traffic` (201).
class TrafficPurchase {
  const TrafficPurchase({required this.orderId, required this.payment});

  final String orderId;
  final CreatedPayment payment;

  factory TrafficPurchase.fromJson(Object? value) {
    final json = asJsonMap(value, 'rd-traffic');
    return TrafficPurchase(
      orderId: reqId(json, 'order_id'),
      payment: CreatedPayment.fromJson(json['payment']),
    );
  }

  @override
  String toString() => 'TrafficPurchase(orderId: $orderId, $payment)';
}

/// The `payment` of [TrafficPurchase]. Open [url] in the system browser,
/// then poll `GET /api/payments/{id}`.
class CreatedPayment {
  const CreatedPayment({
    required this.id,
    required this.state,
    required this.amountCents,
    required this.currency,
    required this.method,
    this.chargeAmountCents,
    this.chargeCurrency,
    required this.url,
  });

  final String id;
  final PaymentState state;
  final int amountCents;
  final String currency;
  final PaymentMethod method;

  /// With Alipay: the amount actually charged, the same values as
  /// [Payment.chargeAmountCents] and [Payment.chargeCurrency]. Otherwise
  /// null.
  final int? chargeAmountCents;
  final String? chargeCurrency;

  /// Nullable, as [Payment.url] is null outside the pending state.
  final String? url;

  factory CreatedPayment.fromJson(Object? value) {
    final json = asJsonMap(value, 'payment');
    return CreatedPayment(
      id: reqId(json, 'id'),
      state: PaymentState.fromWire(json['state']),
      amountCents: reqInt(json, 'amount_cents'),
      currency: reqString(json, 'currency'),
      method: PaymentMethod.fromWire(json['method']),
      chargeAmountCents: optInt(json, 'charge_amount_cents'),
      chargeCurrency: optString(json, 'charge_currency'),
      url: optString(json, 'url'),
    );
  }

  @override
  String toString() => 'CreatedPayment(id: $id, state: ${state.name})';
}
