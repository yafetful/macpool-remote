import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Order _order(String plan, Object? planName) => Order.fromJson(
    {...orderJson(), 'plan': plan, 'plan_name': planName});

void main() {
  group('planDisplayName (document section 7.1, display item 1)', () {
    test('plan_name in the interface language first', () {
      final o = _order('standard', {'zh': '定制版', 'en': 'Custom'});
      expect(planDisplayName(o, zh: true), '定制版');
      expect(planDisplayName(o, zh: false), 'Custom');
    });

    test('then the fixed name of standard / large in that language', () {
      for (final names in [
        null,
        {'zh': null, 'en': null},
        {'zh': '  ', 'en': ''},
      ]) {
        expect(planDisplayName(_order('standard', names), zh: true), '标准版');
        expect(
            planDisplayName(_order('standard', names), zh: false), 'Standard');
        expect(planDisplayName(_order('large', names), zh: true), '大存储版');
        expect(planDisplayName(_order('large', names), zh: false),
            'Large storage');
      }
    });

    test('the fixed name wins over plan_name in the other language', () {
      final o = _order('standard', {'zh': null, 'en': 'Standard plus'});
      expect(planDisplayName(o, zh: true), '标准版');
      expect(planDisplayName(o, zh: false), 'Standard plus');
    });

    test('then plan_name in the other language, then the code', () {
      expect(
          planDisplayName(_order('m4-pro', {'zh': null, 'en': ' Pro '}),
              zh: true),
          'Pro');
      expect(
          planDisplayName(_order('m4-pro', {'zh': '专业版', 'en': ' '}),
              zh: false),
          '专业版');
      expect(planDisplayName(_order('m4-pro', null), zh: true), 'm4-pro');
      expect(planDisplayName(_order('m4-pro', null), zh: false), 'm4-pro');
    });

    test('values are trimmed', () {
      expect(
          planDisplayName(_order('x', {'zh': ' 定制版 ', 'en': null}),
              zh: true),
          '定制版');
    });
  });

  group('shortOrderNumber (document section 7.1, display item 2)', () {
    test('the first 8 characters of a UUID, upper-cased', () {
      expect(shortOrderNumber('ddcf6533-89d9-4c1e-9f00-1234567890ab'),
          'DDCF6533');
      expect(shortOrderNumber('DDCF6533-89D9-4C1E-9F00-1234567890AB'),
          'DDCF6533');
    });

    test('anything else is shown as it is', () {
      for (final id in ['MP-1', 'abc', 'ddcf6533', 'ddcf6533-89d9', '']) {
        expect(shortOrderNumber(id), id);
      }
    });
  });
}
