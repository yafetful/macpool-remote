// Which payment methods can be used now: the portal's client API document,
// section 5, item 7.

import 'json.dart';
import 'payment.dart';

/// The two fields of `GET /api/plans` (no sign-in) the client relies on.
/// Everything else in that response is ignored. Read it together with the
/// machine list.
class PaymentOptions {
  const PaymentOptions({required this.orderingOpen, required this.alipay});

  /// Payments are possible only when true; card is then available. When
  /// false every payment fails with 503 `payments_unavailable`: show no way
  /// to buy.
  final bool orderingOpen;

  /// Null: Alipay is not available.
  final AlipayOption? alipay;

  factory PaymentOptions.fromJson(Object? value) {
    final json = asJsonMap(value, 'plans');
    final alipay = optMap(json, 'alipay');
    return PaymentOptions(
      orderingOpen: reqBool(json, 'ordering_open'),
      alipay: alipay == null ? null : AlipayOption.fromJson(alipay),
    );
  }

  @override
  String toString() =>
      'PaymentOptions(orderingOpen: $orderingOpen, alipay: $alipay)';
}

/// Prices in [priceCurrency] can be paid with Alipay, charged in [currency]
/// at the fixed rate [rateMilli] / 1000.
class AlipayOption {
  const AlipayOption({
    required this.rateMilli,
    required this.currency,
    required this.priceCurrency,
  });

  final int rateMilli;

  /// Currency actually charged, e.g. CNY.
  final String currency;

  /// Currency of the prices this applies to, e.g. USD.
  final String priceCurrency;

  factory AlipayOption.fromJson(Object? value) {
    final json = asJsonMap(value, 'alipay');
    return AlipayOption(
      rateMilli: reqInt(json, 'rate_milli'),
      currency: reqString(json, 'currency'),
      priceCurrency: reqString(json, 'price_currency'),
    );
  }

  @override
  String toString() => 'AlipayOption($priceCurrency -> $currency, '
      'rate_milli: $rateMilli)';
}

/// The payment methods to offer for a traffic pack, in display order.
///
/// [packCurrency] is the order's `rd_hub.currency`. Empty when ordering is
/// closed: then show no way to buy at all. Otherwise card, plus Alipay when
/// it is available and its `price_currency` equals [packCurrency]. Even so,
/// creating the payment may still fail with 409 `payment_method_unavailable`.
List<PaymentMethod> paymentMethodsFor(
  PaymentOptions options, {
  required String? packCurrency,
}) {
  if (!options.orderingOpen) return const [];
  final alipay = options.alipay;
  return [
    PaymentMethod.card,
    if (alipay != null &&
        packCurrency != null &&
        alipay.priceCurrency == packCurrency)
      PaymentMethod.alipay,
  ];
}

/// Estimated Alipay charge for a price of [cents] (in
/// [AlipayOption.priceCurrency]), in minor units of [AlipayOption.currency]:
/// `cents * rate_milli / 1000`, rounded half up.
///
/// This is only an estimate: label it "approx.". The exact charge is
/// [Payment.chargeAmountCents] of the created payment, read with
/// `GET /api/payments/{id}`. Returns null for a negative
/// price or a rate that is not positive.
int? estimateAlipayCents(int cents, AlipayOption alipay) {
  if (cents < 0 || alipay.rateMilli <= 0) return null;
  return (cents * alipay.rateMilli + 500) ~/ 1000;
}
