// Test helpers for the state layer: a fake portal behind MockClient, and a
// harness that wires the controllers to in-memory stores. All values are
// fake.

import 'dart:async';
import 'dart:convert';

// fake_async comes with flutter_test but is not declared in the RustDesk
// tree's pubspec.yaml.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../api/fixtures.dart';

const kBase = 'https://portal.example.com';
const kLoginId = 'login-test-1';
const kTokenPath = 'POST /api/client/login/$kLoginId/token';

/// Every secret value the fixtures contain.
const kSecretValues = [
  'fake-token',
  'fake-mac-password',
  'fake-remote-password',
  'test-user',
  'RD-TEST-0001',
  'UU-TEST-0001',
];

typedef Responder = FutureOr<http.Response> Function(http.Request r);

http.Response jsonResponse(Object? body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status,
        headers: {'content-type': 'application/json'});

http.Response errorResponse(int status, String code, {int? retryAfter}) =>
    jsonResponse({
      'detail': {
        'code': code,
        'message': 'test',
        if (retryAfter != null) 'retry_after': retryAfter,
      }
    }, status);

http.Response networkDown(http.Request _) =>
    throw http.ClientException('connection refused');

http.Response gatewayDown(http.Request _) =>
    http.Response('<html>bad gateway</html>', 503);

Map<String, dynamic> loginJson({int expiresIn = 600, int interval = 2}) => {
      'id': kLoginId,
      'code': '123456',
      'url': '$kBase/client-login?request=$kLoginId',
      'register_url': '$kBase/register?next=%2Fclient-login',
      'expires_in': expiresIn,
      'interval': interval,
    };

Map<String, dynamic> approvedJson() => {
      'state': 'approved',
      'token': 'fake-token',
      'email': 'c@example.com',
      'idle_lifetime': 7776000,
    };

Map<String, dynamic> meJson({int unread = 0, String? displayName}) => {
      'email': 'c@example.com',
      'display_name': displayName,
      'locale': 'en',
      'unread': unread,
      'email_verified': true,
      'suspended': null,
    };

Map<String, dynamic> configJson({
  String? minimum,
  String? latest,
}) =>
    {
      'minimum_version': minimum,
      'latest_version': latest,
      'download_url': '$kBase/remote',
      'tool_downloads': {
        'uu': 'https://uu.example.com/',
        'rustdesk': 'https://rustdesk.example.com/',
      },
    };

Map<String, dynamic> plansJson({bool open = true, bool alipay = false}) => {
      'ordering_open': open,
      'alipay': alipay
          ? {'rate_milli': 7200, 'currency': 'CNY', 'price_currency': 'USD'}
          : null,
      'plans': [],
    };

/// The portal: answers by `METHOD /path`; unknown routes answer 404 without
/// a code.
class FakePortal {
  final routes = <String, Responder>{};
  final requests = <http.Request>[];

  late final http.Client client = MockClient((r) async {
    requests.add(r);
    final h = routes['${r.method} ${r.url.path}'];
    if (h == null) return http.Response('not found', 404);
    return h(r);
  });

  void on(String route, Responder r) => routes[route] = r;
  void json(String route, Object? body, [int status = 200]) =>
      routes[route] = (_) => jsonResponse(body, status);

  int count(String route) =>
      requests.where((r) => '${r.method} ${r.url.path}' == route).length;

  List<http.Request> of(String route) => requests
      .where((r) => '${r.method} ${r.url.path}' == route)
      .toList(growable: false);

  /// A signed-in portal with one active machine.
  void standard({List<Map<String, dynamic>>? orders}) {
    json('GET /api/client/config', configJson());
    json('GET /api/me', meJson());
    json('GET /api/orders', orders ?? [orderJson()]);
    json('GET /api/plans', plansJson());
    json('POST /api/logout', {'ok': true});
    json('POST /api/client/login', loginJson(), 201);
    json(kTokenPath, {'state': 'pending'});
  }

  /// Every route fails as when the portal cannot be reached.
  void allDown() {
    for (final k in [
      'GET /api/client/config',
      'GET /api/me',
      'GET /api/orders',
      'GET /api/plans',
      'POST /api/logout',
    ]) {
      routes[k] = networkDown;
    }
  }
}

/// Wires the controllers to a [FakePortal] and in-memory stores inside a
/// [FakeAsync] zone. Create it inside `fakeAsync`.
class Harness {
  Harness(
    this.async, {
    FakePortal? portal,
    SecretStore? secrets,
    CacheStore? cache,
    this.appVersion = '2.0.0',
  })  : portal = portal ?? FakePortal(),
        secrets = secrets ?? InMemorySecretStore(),
        cache = cache ?? InMemoryCacheStore() {
    storage = MacPoolStorage(secrets: this.secrets, cache: this.cache);
    api = MacPoolApi(
      userAgent: 'MacPoolRemote/2.0.0 (macOS; arm64)',
      baseUrl: kBase,
      httpClient: this.portal.client,
    );
    session = SessionController(
      api: api,
      storage: storage,
      appVersion: appVersion,
      deviceName: 'Test-PC',
      platform: ClientPlatform.macOS,
      openUrl: (u) async {
        opened.add(u);
        return openResult;
      },
      now: now,
      newPkce: () => pkce,
    );
  }

  static final t0 = DateTime.utc(2026, 12, 19, 8, 30);

  final FakeAsync async;
  final FakePortal portal;
  final SecretStore secrets;
  final CacheStore cache;
  final String appVersion;
  late final MacPoolStorage storage;
  late final MacPoolApi api;
  late final SessionController session;
  MachinesController? _machines;
  TrafficPurchaseController? _purchases;
  NotificationsController? _notifications;
  PortalLinks? _links;

  final pkce = Pkce.fromVerifier('v' * 64);
  final opened = <Uri>[];
  bool openResult = true;

  DateTime now() => t0.add(async.elapsed);

  MachinesController machines({bool active = true}) => _machines ??=
      MachinesController(
          api: api,
          session: session,
          storage: storage,
          active: active,
          now: now);

  Future<bool> _open(Uri u) async {
    opened.add(u);
    return openResult;
  }

  TrafficPurchaseController purchases() =>
      _purchases ??= TrafficPurchaseController(
          api: api,
          session: session,
          machines: machines(),
          openUrl: _open,
          now: now);

  NotificationsController notifications() => _notifications ??=
      NotificationsController(api: api, session: session, now: now);

  PortalLinks links() =>
      _links ??= PortalLinks(api: api, session: session, openUrl: _open);

  void flush() => async.flushMicrotasks();

  void elapse(Duration d) => async.elapse(d);

  /// Runs [f] and the microtasks it queues, and returns its result.
  T run<T>(Future<T> Function() f) {
    T? result;
    Object? error;
    var done = false;
    f().then((v) {
      result = v;
      done = true;
    }, onError: (Object e) {
      error = e;
      done = true;
    });
    async.flushMicrotasks();
    if (error != null) throw error!;
    if (!done) throw StateError('future did not complete');
    return result as T;
  }

  Future<void> storeToken() => secrets.write(StorageKeys.token, 'fake-token');

  void dispose() {
    _purchases?.dispose();
    _notifications?.dispose();
    _links?.dispose();
    _machines?.dispose();
    session.dispose();
  }
}

/// Runs [body] in a fake-time zone with a fresh [Harness].
void withHarness(void Function(Harness h) body,
    {FakePortal? portal, SecretStore? secrets, CacheStore? cache}) {
  fakeAsync((async) {
    final h =
        Harness(async, portal: portal, secrets: secrets, cache: cache);
    body(h);
    h.dispose();
    async.flushMicrotasks();
  });
}
