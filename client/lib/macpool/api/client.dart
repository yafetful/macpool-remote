// HTTP client for the portal API; endpoints are grouped as in the portal's
// client API document.

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'account.dart';
import 'auth.dart';
import 'config.dart';
import 'errors.dart';
import 'json.dart';
import 'notification.dart';
import 'order.dart';
import 'payment.dart';
import 'payment_options.dart';
import 'pkce.dart';
import 'web_paths.dart';

const kDefaultBaseUrl = 'https://macpool.io';

/// Builds the `User-Agent` value `MacPoolRemote/<version> (<system>; <arch>)`,
/// e.g. `MacPoolRemote/2.0.0 (macOS; arm64)`. Characters that do not belong
/// in a header value, and the separators `(`, `)` and `;`, are replaced
/// with `_`.
String buildUserAgent({
  required String version,
  required String system,
  required String arch,
}) {
  String clean(String s) =>
      s.trim().replaceAll(RegExp(r'[^\x21-\x7E]|[();]'), '_');
  return 'MacPoolRemote/${clean(version)} (${clean(system)}; ${clean(arch)})';
}

/// Client for the MacPool portal's public HTTP API.
///
/// Every failed request throws [MacPoolApiException]. Calling an endpoint
/// that needs sign-in while [token] is null throws [StateError] without
/// sending anything.
class MacPoolApi {
  MacPoolApi({
    required this.userAgent,
    String baseUrl = kDefaultBaseUrl,
    http.Client? httpClient,
    this.token,
    this.timeout = const Duration(seconds: 30),
  })  : baseUrl = _trimSlashes(baseUrl),
        _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null;

  final String baseUrl;

  /// See [buildUserAgent].
  final String userAgent;

  /// Applies separately to waiting for the response headers and to reading
  /// the body.
  final Duration timeout;

  /// Bearer token from sign-in. Null when signed out.
  String? token;

  final http.Client _http;
  final bool _ownsHttp;

  static String _trimSlashes(String url) {
    var u = url.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  static String _seg(String s) => Uri.encodeComponent(s);

  /// Closes the HTTP client if this object created it.
  void close() {
    if (_ownsHttp) _http.close();
  }

  // --- Version and downloads (no sign-in) ---

  /// `GET /api/client/config`. When it fails, keep using the last config
  /// read; with none, there is no requirement. Never block the customer.
  Future<ClientConfig> getConfig() async {
    const endpoint = 'GET /api/client/config';
    final body = await _send('GET', '/api/client/config',
        auth: false, endpoint: endpoint);
    return _parse(body, endpoint, ClientConfig.fromJson);
  }

  // --- Sign-in (no sign-in) ---

  /// `POST /api/client/login`. [deviceName] is trimmed and cut to 100
  /// characters; an empty name throws [ArgumentError].
  Future<LoginStart> startLogin({
    required Pkce pkce,
    required String deviceName,
    required ClientPlatform platform,
    required String version,
  }) async {
    final name = normalizeDeviceName(deviceName);
    if (name == null) {
      throw ArgumentError.value(deviceName, 'deviceName', 'must not be empty');
    }
    const endpoint = 'POST /api/client/login';
    final body = await _send('POST', '/api/client/login',
        auth: false,
        body: {
          'challenge': pkce.challenge,
          'device_name': name,
          'platform': platform.wire,
          'version': version,
        },
        endpoint: endpoint);
    return _parse(body, endpoint, LoginStart.fromJson);
  }

  /// `POST /api/client/login/{id}/token`. Poll every [LoginStart.interval].
  Future<TokenPollResult> pollLoginToken(String loginId, Pkce pkce) async {
    const endpoint = 'POST /api/client/login/{id}/token';
    final body = await _send('POST', '/api/client/login/${_seg(loginId)}/token',
        auth: false, body: {'verifier': pkce.verifier}, endpoint: endpoint);
    return _parse(body, endpoint, TokenPollResult.fromJson);
  }

  /// `POST /api/logout`: the token stops working at once. The caller must
  /// also clear the stored token and cached data.
  Future<void> logout() async {
    await _send('POST', '/api/logout', endpoint: 'POST /api/logout');
  }

  /// `GET /api/sessions`: devices signed in to this account.
  Future<List<SignedInSession>> getSessions() async {
    const endpoint = 'GET /api/sessions';
    final body = await _send('GET', '/api/sessions', endpoint: endpoint);
    return _parse(
        body,
        endpoint,
        (v) => asJsonList(v, 'sessions')
            .map(SignedInSession.fromJson)
            .toList(growable: false));
  }

  // --- Account ---

  Future<Account> getMe() async {
    const endpoint = 'GET /api/me';
    final body = await _send('GET', '/api/me', endpoint: endpoint);
    return _parse(body, endpoint, Account.fromJson);
  }

  /// The active announcement from `GET /api/status` (no sign-in), or null.
  Future<Notice?> getNotice() async {
    const endpoint = 'GET /api/status';
    final body =
        await _send('GET', '/api/status', auth: false, endpoint: endpoint);
    return _parse(body, endpoint, Notice.fromStatusJson);
  }

  // --- Payments ---

  Future<Payment> getPayment(String paymentId) async {
    const endpoint = 'GET /api/payments/{id}';
    final body = await _send('GET', '/api/payments/${_seg(paymentId)}',
        endpoint: endpoint);
    return _parse(body, endpoint, Payment.fromJson);
  }

  /// The payment methods usable now, from `GET /api/plans` (no sign-in).
  /// See [paymentMethodsFor].
  Future<PaymentOptions> getPaymentOptions() async {
    const endpoint = 'GET /api/plans';
    final body =
        await _send('GET', '/api/plans', auth: false, endpoint: endpoint);
    return _parse(body, endpoint, PaymentOptions.fromJson);
  }

  // --- Signed-in links into the portal ---

  /// `POST /api/client/web-link`. Use [WebPaths] for [path]. Fetch a new
  /// link on every click: it works once, within a minute.
  Future<WebLink> createWebLink(String path) async {
    if (!WebPaths.isValidWebLinkPath(path)) {
      throw ArgumentError.value(path, 'path', 'not a portal page path');
    }
    const endpoint = 'POST /api/client/web-link';
    final body = await _send('POST', '/api/client/web-link',
        body: {'path': path}, endpoint: endpoint);
    return _parse(body, endpoint, WebLink.fromJson);
  }

  // --- Orders ---

  /// All orders of the account, newest first, ended ones included.
  Future<List<Order>> getOrders() async {
    const endpoint = 'GET /api/orders';
    final body = await _send('GET', '/api/orders', endpoint: endpoint);
    return _parse(body, endpoint, Order.listFromJson);
  }

  Future<Order> getOrder(String orderId) async {
    const endpoint = 'GET /api/orders/{id}';
    final body =
        await _send('GET', '/api/orders/${_seg(orderId)}', endpoint: endpoint);
    return _parse(body, endpoint, Order.fromJson);
  }

  /// `POST /api/orders/{id}/rd-hub`. Switching restarts RustDesk on the Mac
  /// and drops any running session: warn before calling. Then poll the
  /// order until `rd_hub.settled`.
  Future<RdHubToggle> setRdHub(String orderId, {required bool on}) async {
    const endpoint = 'POST /api/orders/{id}/rd-hub';
    final body = await _send('POST', '/api/orders/${_seg(orderId)}/rd-hub',
        body: {'on': on}, endpoint: endpoint);
    return _parse(body, endpoint, RdHubToggle.fromJson);
  }

  /// `POST /api/orders/{id}/rd-traffic`. [gb] must be one of
  /// `rd_hub.packs`. Buying again with another [method] replaces the
  /// previous unpaid payment.
  Future<TrafficPurchase> buyRdTraffic(
    String orderId, {
    required int gb,
    PaymentMethod method = PaymentMethod.card,
  }) async {
    if (method == PaymentMethod.other) {
      throw ArgumentError.value(method, 'method', 'must be card or alipay');
    }
    const endpoint = 'POST /api/orders/{id}/rd-traffic';
    final body = await _send('POST', '/api/orders/${_seg(orderId)}/rd-traffic',
        body: {'gb': gb, 'method': method.wire}, endpoint: endpoint);
    return _parse(body, endpoint, TrafficPurchase.fromJson);
  }

  // --- Notifications ---

  /// The latest 50 notifications, newest first.
  Future<List<PortalNotification>> getNotifications() async {
    const endpoint = 'GET /api/notifications';
    final body = await _send('GET', '/api/notifications', endpoint: endpoint);
    return _parse(body, endpoint, PortalNotification.listFromJson);
  }

  Future<void> markAllNotificationsRead() async {
    await _send('POST', '/api/notifications/read',
        endpoint: 'POST /api/notifications/read');
  }

  Future<void> markNotificationRead(int id) async {
    await _send('POST', '/api/notifications/$id/read',
        endpoint: 'POST /api/notifications/{id}/read');
  }

  // --- Transport ---

  /// Sends a request and returns the decoded JSON body of a 2xx response
  /// (null for an empty body).
  Future<Object?> _send(
    String method,
    String path, {
    bool auth = true,
    Object? body,
    String? endpoint,
  }) async {
    final label = endpoint ?? '$method $path';
    final request = http.Request(method, Uri.parse('$baseUrl$path'));
    // Do not follow redirects: they are not part of the API, and the
    // Authorization header must not travel to another URL.
    request.followRedirects = false;
    request.headers['User-Agent'] = userAgent;
    request.headers['Accept'] = 'application/json';
    if (auth) {
      final t = token;
      if (t == null || t.isEmpty) {
        throw StateError('$label needs sign-in, but there is no token');
      }
      request.headers['Authorization'] = 'Bearer $t';
    }
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.bodyBytes = utf8.encode(jsonEncode(body));
    }

    final http.Response response;
    try {
      final streamed = await _http.send(request).timeout(timeout);
      response = await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      throw MacPoolApiException(
          kind: ApiFailureKind.network,
          endpoint: label,
          debugMessage: 'timed out');
    } on Exception catch (e) {
      // http.ClientException (which also covers socket errors) and other
      // I/O exceptions such as TLS failures. The cause's text is not kept:
      // it is not needed and may contain the URL.
      throw MacPoolApiException(
          kind: ApiFailureKind.network,
          endpoint: label,
          debugMessage: e.runtimeType.toString());
    }

    final status = response.statusCode;
    if (status < 200 || status > 299) {
      throw exceptionFromResponse(
        statusCode: status,
        bodyBytes: response.bodyBytes,
        headers: response.headers,
        endpoint: label,
      );
    }
    if (response.bodyBytes.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw MacPoolApiException(
          kind: ApiFailureKind.unexpected,
          statusCode: status,
          endpoint: label,
          debugMessage: 'response is not JSON');
    }
  }

  /// Runs [fromJson] and turns a [FormatException] into
  /// [MacPoolApiException].
  T _parse<T>(
      Object? json, String endpoint, T Function(Object? json) fromJson) {
    try {
      return fromJson(json);
    } on FormatException catch (e) {
      throw MacPoolApiException(
          kind: ApiFailureKind.unexpected,
          endpoint: endpoint,
          debugMessage: 'bad response: ${e.message}');
    }
  }
}
