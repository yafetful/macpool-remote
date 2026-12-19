import 'dart:convert';

import 'json.dart';

/// Error codes the portal documents for the endpoints this client uses.
///
/// Codes are for the program; the UI shows its own text for each. Codes the
/// client does not know map to [other] and must be shown with a generic text.
enum ApiErrorCode {
  notSignedIn('not_signed_in'),
  tooManyRequests('too_many_requests'),
  wrongVerifier('wrong_verifier'),
  accountSuspended('account_suspended'),
  noSuchPayment('no_such_payment'),
  invalidPath('invalid_path'),
  clientRequired('client_required'),
  noSuchOrder('no_such_order'),
  rdHubAlreadyOn('rd_hub_already_on'),
  rdHubNotOn('rd_hub_not_on'),
  rdHubUnavailable('rd_hub_unavailable'),
  machineNotInService('machine_not_in_service'),
  orderOnHold('order_on_hold'),
  orderEnding('order_ending'),
  orderMoving('order_moving'),
  rdPackNotForSale('rd_pack_not_for_sale'),
  orderInGrace('order_in_grace'),
  paymentMethodUnavailable('payment_method_unavailable'),
  paymentProviderError('payment_provider_error'),
  paymentsUnavailable('payments_unavailable'),
  noSuchNotification('no_such_notification'),

  /// Unknown code, or no code at all.
  other('');

  const ApiErrorCode(this.wire);
  final String wire;

  static ApiErrorCode fromWire(Object? value) =>
      enumFromWire(value, values, (c) => c.wire, other);
}

/// What kind of failure a request ended in. The UI picks its message from
/// this first and from [MacPoolApiException.code] second.
enum ApiFailureKind {
  /// Could not connect, or no response before the timeout: "network
  /// unreachable".
  network,

  /// 502, 503 or 504 without an error code the client knows: the portal is
  /// briefly unavailable (usually a deploy). "Service temporarily
  /// unavailable, try again later".
  serviceUnavailable,

  /// 401 with code `not_signed_in`: the token can no longer be used. Go back
  /// to sign-in and clear cached connection details.
  signedOut,

  /// The portal answered with `{"detail": {"code": ...}}`; see
  /// [MacPoolApiException.code].
  rejected,

  /// Anything else: 422 with a list as `detail`, an error body that is not
  /// the documented shape, or a success body the client cannot read. Shown
  /// as "unknown error".
  unexpected,
}

/// The single exception type the API client throws for failed requests.
///
/// It never contains the request body, the token or any password.
class MacPoolApiException implements Exception {
  const MacPoolApiException({
    required this.kind,
    this.statusCode,
    this.code = ApiErrorCode.other,
    this.rawCode,
    this.debugMessage,
    this.retryAfter,
    this.endpoint,
  });

  final ApiFailureKind kind;

  /// HTTP status, or null when there was no response.
  final int? statusCode;

  final ApiErrorCode code;

  /// The code as sent by the portal, including codes this client does not
  /// know. Null when the body had no code.
  final String? rawCode;

  /// The portal's English `message`, or a local description for
  /// [ApiFailureKind.unexpected]. For logs only; never show it to customers.
  final String? debugMessage;

  /// From `retry_after` in the body, else from the `Retry-After` header.
  /// Only sent with 429.
  final Duration? retryAfter;

  /// Method and path of the request, e.g. `GET /api/orders`.
  final String? endpoint;

  bool get isRateLimited => statusCode == 429;

  @override
  String toString() {
    final parts = <String>[kind.name];
    if (endpoint != null) parts.add(endpoint!);
    if (statusCode != null) parts.add('HTTP $statusCode');
    if (rawCode != null) parts.add('code=$rawCode');
    if (retryAfter != null) parts.add('retry_after=${retryAfter!.inSeconds}s');
    if (debugMessage != null) parts.add(debugMessage!);
    return 'MacPoolApiException(${parts.join(', ')})';
  }
}

/// Turns a non-2xx response into a [MacPoolApiException].
MacPoolApiException exceptionFromResponse({
  required int statusCode,
  required List<int> bodyBytes,
  required Map<String, String> headers,
  String? endpoint,
}) {
  JsonMap? detail;
  try {
    final decoded = jsonDecode(utf8.decode(bodyBytes));
    if (decoded is Map && decoded['detail'] is Map) {
      detail = asJsonMap(decoded['detail'], 'detail');
    }
  } on FormatException {
    // Not JSON: 502/503/504 from a proxy, for example.
  }

  final rawCode = detail?['code'] is String ? detail!['code'] as String : null;
  final message =
      detail?['message'] is String ? detail!['message'] as String : null;
  final code = ApiErrorCode.fromWire(rawCode);

  Duration? retryAfter;
  final bodyRetry = detail?['retry_after'];
  if (bodyRetry is num && bodyRetry >= 0) {
    retryAfter = Duration(seconds: bodyRetry.ceil());
  } else {
    // Only the delta-seconds form; an HTTP-date is ignored.
    final header = int.tryParse((headers['retry-after'] ?? '').trim());
    if (header != null && header >= 0) retryAfter = Duration(seconds: header);
  }

  final ApiFailureKind kind;
  if (statusCode == 401 && code == ApiErrorCode.notSignedIn) {
    kind = ApiFailureKind.signedOut;
  } else if (statusCode == 502 || statusCode == 503 || statusCode == 504) {
    // SPEC-QUESTION: section 1 item 5 says 502/503/504 mean "temporarily
    // unavailable", but section 7.4 documents 502 `payment_provider_error`
    // and 503 `payments_unavailable` with a JSON body. We keep a known code
    // as `rejected` and treat everything else (non-JSON, no code, unknown
    // code) as serviceUnavailable.
    kind = code == ApiErrorCode.other
        ? ApiFailureKind.serviceUnavailable
        : ApiFailureKind.rejected;
  } else if (rawCode != null) {
    // A 422 with an object `detail` (e.g. `invalid_path`) lands here too;
    // the 422 with a list `detail` has no code and becomes `unexpected`.
    kind = ApiFailureKind.rejected;
  } else {
    kind = ApiFailureKind.unexpected;
  }

  return MacPoolApiException(
    kind: kind,
    statusCode: statusCode,
    code: code,
    rawCode: rawCode,
    debugMessage: message,
    retryAfter: retryAfter,
    endpoint: endpoint,
  );
}
