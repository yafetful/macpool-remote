// Portal pages for signed-in links: the portal's client API document,
// section 6.

/// Portal pages the client may open through `POST /api/client/web-link`.
/// Each function returns a `path` for `MacPoolApi.createWebLink`.
abstract final class WebPaths {
  static String _order(String orderId) =>
      '/orders/${Uri.encodeComponent(orderId)}';

  /// Order (machine panel).
  static String order(String orderId) => _order(orderId);
  static String reinstall(String orderId) => '${_order(orderId)}#reinstall';

  /// End the term early, cancel the order, leave the queue.
  static String end(String orderId) => '${_order(orderId)}#end';
  static String software(String orderId) => '${_order(orderId)}#software';
  static String sshKey(String orderId) => '${_order(orderId)}#ssh-key';
  static String vpnKey(String orderId) => '${_order(orderId)}#vpn-key';
  static String egress(String orderId) => '${_order(orderId)}#egress';

  /// The page for changing the egress.
  static String changeEgress(String orderId) => '${_order(orderId)}/egress';
  static String remoteDesktop(String orderId) =>
      '${_order(orderId)}#remote-desktop';
  static String renew(String orderId) => '${_order(orderId)}/renew';

  static const orders = '/orders';
  static const newOrder = '/order';
  static const redeem = '/redeem';
  static const notifications = '/notifications';
  static const billing = '/billing';
  static String receipt(String paymentId) =>
      '/billing/${Uri.encodeComponent(paymentId)}';

  /// Account settings (password, two-factor authentication, language).
  static const account = '/account';
  static const devices = '/account#devices';

  // Pages that need no sign-in: open them directly with [publicPageUrl].
  static const terms = '/terms';
  static const privacy = '/privacy';
  static const help = '/help';
  static const faq = '/faq';
  static const download = '/remote';

  static const _public = {terms, privacy, help, faq, download};

  /// Whether [path] is one of the pages that need no sign-in. Open those
  /// with [publicPageUrl]; no web link is needed.
  static bool isPublicPage(String path) => _public.contains(path);

  /// Whether [path] is acceptable to `web-link`: starts with `/`, is not
  /// protocol-relative and is not under `/api/`. The portal checks this
  /// too (422 `invalid_path`); this only catches mistakes early.
  static bool isValidWebLinkPath(String path) =>
      path.startsWith('/') &&
      !path.startsWith('//') &&
      path != '/api' &&
      !path.startsWith('/api/') &&
      !path.startsWith('/api?') &&
      !path.startsWith('/api#');
}

/// URL of a page that needs no sign-in ([WebPaths.terms] and the like).
String publicPageUrl(String baseUrl, String path) {
  var base = baseUrl;
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  return '$base$path';
}
