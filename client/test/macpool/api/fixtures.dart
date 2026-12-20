// Example responses shaped like the ones in the portal's client API
// document.
// All values are fake.

Map<String, dynamic> rdHubJson({
  bool available = true,
  bool on = true,
  bool eligible = true,
  bool settled = true,
  String? refusal,
  int? giftGb,
  Object? traffic = const _Default(),
  List<Map<String, dynamic>>? packs,
  // Left out unless given: an older portal did not send it.
  List<Map<String, dynamic>>? packsOnSale,
}) =>
    {
      'available': available,
      'on': on,
      'eligible': eligible,
      'settled': settled,
      'refusal': refusal,
      'gift_gb': giftGb,
      'traffic': traffic is _Default ? trafficJson() : traffic,
      'packs': packs ??
          [
            {'gb': 50, 'cents': 590},
            {'gb': 100, 'cents': 1190},
          ],
      if (packsOnSale != null) 'packs_on_sale': packsOnSale,
      'currency': 'USD',
    };

Map<String, dynamic> trafficJson({
  int total = 100000000000,
  int used = 1288490188,
  bool exhausted = false,
}) =>
    {
      'total_bytes': total,
      'gift_bytes': total,
      'used_bytes': used,
      'remaining_bytes': total - used,
      'exhausted': exhausted,
      'as_of': '2026-12-19T08:30:00Z',
    };

Map<String, dynamic> accessJson() => {
      'username': 'test-user',
      'password': 'fake-mac-password',
      'remote_password': 'fake-remote-password',
      'rustdesk_id': 'RD-TEST-0001',
      'uu_device_code': 'UU-TEST-0001',
    };

Map<String, dynamic> orderJson({
  String id = 'efd93e24-3850-47be-aeb0-baf5ea68002c',
  String state = 'active',
  bool onHold = false,
  String? holdReason,
  bool reconfiguring = false,
  bool reinstalling = false,
  bool moving = false,
  Object? access = const _Default(),
  Object? rdHub = const _Default(),
  Object? pendingPayment,
}) =>
    {
      'id': id,
      'plan': 'm4-test',
      'plan_name': {'zh': null, 'en': 'Test plan'},
      'state': state,
      'term_unit': 'month',
      'expires_at': '2027-01-19T08:30:00Z',
      'grace_ends_at': null,
      'ends_at': null,
      'on_hold': onHold,
      'hold_reason': holdReason,
      'reconfiguring': reconfiguring,
      'reinstalling': reinstalling,
      'moving': moving,
      'access': access is _Default ? accessJson() : access,
      'presence': {'state': 'online', 'last_seen_at': '2026-12-19T08:29:00Z'},
      'rd_hub': rdHub is _Default ? rdHubJson() : rdHub,
      'pending_payment': pendingPayment,
      'created_at': '2026-12-01T00:00:00Z',
    };

Map<String, dynamic> paymentJson({String state = 'pending'}) => {
      'id': 'pay-test-1',
      'order_id': 'efd93e24-3850-47be-aeb0-baf5ea68002c',
      'purpose': 'rd_traffic',
      'state': state,
      'amount_cents': 590,
      'currency': 'USD',
      'method': 'card',
      'charge_amount_cents': null,
      'charge_currency': null,
      'url': state == 'pending' ? 'https://checkout.example.com/test' : null,
      'rd_bytes': 50000000000,
      'created_at': '2026-12-19T08:30:00Z',
      'confirmed_at': null,
    };

class _Default {
  const _Default();
}
