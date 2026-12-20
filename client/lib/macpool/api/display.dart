// How a machine's plan name and its order number are shown: the same rules
// as the portal's web pages and emails (the portal's client API document,
// section 7.1, "display", items 1 and 2).

import 'order.dart';

/// The plan names the portal fixes for these two codes (it says it will
/// never add to this table; later plans carry their names in `plan_name`).
const _fixedPlanNames = {
  'standard': (zh: '标准版', en: 'Standard'),
  'large': (zh: '大存储版', en: 'Large storage'),
};

String? _value(String? s) {
  final t = s?.trim();
  return t == null || t.isEmpty ? null : t;
}

/// The plan name to show for [order] in a Chinese ([zh]) or any other
/// (English) interface. The first value that is not empty after trimming:
/// `plan_name` in the interface's language, the fixed name of the plan code
/// in that language, `plan_name` in the other language, the plan code.
String planDisplayName(Order order, {required bool zh}) {
  final names = order.planName;
  final fixed = _fixedPlanNames[order.plan];
  return _value(zh ? names.zh : names.en) ??
      _value(zh ? fixed?.zh : fixed?.en) ??
      _value(zh ? names.en : names.zh) ??
      order.plan;
}

final _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

/// The order number shown to (and copied by) the customer: the first 8
/// characters of the order's `id` (a lower-case UUID) in upper case, e.g.
/// `ddcf6533-89d9-...` -> `DDCF6533`; what the portal's pages, emails and
/// support use. An `id` that is not UUID-shaped (older data) is shown as
/// it is. Only for display: API calls and portal paths always use the full
/// `id`, and an order is never looked up by this number.
String shortOrderNumber(String id) =>
    _uuid.hasMatch(id) ? id.substring(0, 8).toUpperCase() : id;
