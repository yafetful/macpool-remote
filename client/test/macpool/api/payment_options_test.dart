import 'package:flutter_hbb/macpool/api/payment.dart';
import 'package:flutter_hbb/macpool/api/payment_options.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const alipayUsd =
      AlipayOption(rateMilli: 7200, currency: 'CNY', priceCurrency: 'USD');

  group('PaymentOptions.fromJson', () {
    test('reads the two documented fields and ignores everything else', () {
      final o = PaymentOptions.fromJson({
        'ordering_open': true,
        'alipay': {
          'rate_milli': 7200,
          'currency': 'CNY',
          'price_currency': 'USD',
          'extra': 'ignored',
        },
        'plans': [
          {'code': 'm4-test', 'cents': 1}
        ],
        'regions': ['x'],
      });
      expect(o.orderingOpen, isTrue);
      expect(o.alipay!.rateMilli, 7200);
      expect(o.alipay!.currency, 'CNY');
      expect(o.alipay!.priceCurrency, 'USD');
    });

    test('alipay is nullable', () {
      final o =
          PaymentOptions.fromJson({'ordering_open': false, 'alipay': null});
      expect(o.orderingOpen, isFalse);
      expect(o.alipay, isNull);
      expect(PaymentOptions.fromJson({'ordering_open': true}).alipay, isNull);
    });

    test('missing ordering_open is a FormatException', () {
      expect(() => PaymentOptions.fromJson({'alipay': null}),
          throwsFormatException);
    });
  });

  group('paymentMethodsFor', () {
    test('ordering closed: nothing, even with Alipay configured', () {
      expect(
          paymentMethodsFor(
              const PaymentOptions(orderingOpen: false, alipay: alipayUsd),
              packCurrency: 'USD'),
          isEmpty);
    });

    test('ordering open, no Alipay: card only', () {
      expect(
          paymentMethodsFor(
              const PaymentOptions(orderingOpen: true, alipay: null),
              packCurrency: 'USD'),
          [PaymentMethod.card]);
    });

    test('Alipay when its price currency equals the pack currency', () {
      expect(
          paymentMethodsFor(
              const PaymentOptions(orderingOpen: true, alipay: alipayUsd),
              packCurrency: 'USD'),
          [PaymentMethod.card, PaymentMethod.alipay]);
    });

    test('no Alipay when the currencies differ or the pack has none', () {
      const options = PaymentOptions(orderingOpen: true, alipay: alipayUsd);
      expect(paymentMethodsFor(options, packCurrency: 'EUR'),
          [PaymentMethod.card]);
      expect(
          paymentMethodsFor(options, packCurrency: null), [PaymentMethod.card]);
    });
  });

  group('estimateAlipayCents', () {
    test('cents * rate_milli / 1000', () {
      // 5.90 USD at 7.2 = 42.48 CNY.
      expect(estimateAlipayCents(590, alipayUsd), 4248);
      expect(estimateAlipayCents(1190, alipayUsd), 8568);
      expect(estimateAlipayCents(0, alipayUsd), 0);
    });

    test('rounds half up', () {
      const rate =
          AlipayOption(rateMilli: 7255, currency: 'CNY', priceCurrency: 'USD');
      expect(estimateAlipayCents(1, rate), 7); // 7.255
      expect(estimateAlipayCents(2, rate), 15); // 14.51
      const half =
          AlipayOption(rateMilli: 1500, currency: 'CNY', priceCurrency: 'USD');
      expect(estimateAlipayCents(1, half), 2); // 1.5
      expect(estimateAlipayCents(3, half), 5); // 4.5
    });

    test('no estimate for a negative price or a non-positive rate', () {
      expect(estimateAlipayCents(-1, alipayUsd), isNull);
      expect(
          estimateAlipayCents(
              590,
              const AlipayOption(
                  rateMilli: 0, currency: 'CNY', priceCurrency: 'USD')),
          isNull);
    });
  });
}
