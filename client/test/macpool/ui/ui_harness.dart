// Test helpers for the UI: the real controllers on a fake portal, driven by
// the widget tester's fake time. All values are fake.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_hbb/macpool/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../api/fixtures.dart';
import '../state/harness.dart';

/// 1 GB as the portal counts it (decimal).
const kGb = 1000000000;

String iso(DateTime t) => t.toUtc().toIso8601String();

/// An order shaped like the portal's, with readable defaults.
Map<String, dynamic> uiOrder({
  required String id,
  String zh = '标准版',
  String en = 'Standard',
  String state = 'active',
  String termUnit = 'month',
  DateTime? expires,
  DateTime? graceEnds,
  DateTime? ends,
  bool onHold = false,
  bool reconfiguring = false,
  bool reinstalling = false,
  bool moving = false,
  bool withAccess = true,
  Map<String, dynamic>? access,
  String? holdReason,
  bool withHub = true,
  Map<String, dynamic>? hub,
  String? presence = 'online',
  DateTime? lastSeen,
}) {
  final base = orderJson(
    id: id,
    state: state,
    holdReason: holdReason,
    onHold: onHold,
    reconfiguring: reconfiguring,
    reinstalling: reinstalling,
    moving: moving,
  );
  return {
    ...base,
    'plan_name': {'zh': zh, 'en': en},
    'term_unit': termUnit,
    'expires_at': expires == null ? null : iso(expires),
    'grace_ends_at': graceEnds == null ? null : iso(graceEnds),
    'ends_at': ends == null ? null : iso(ends),
    if (!withAccess) 'access': null,
    if (withAccess && access != null) 'access': access,
    'rd_hub': withHub ? (hub ?? rdHubJson()) : null,
    'presence': presence == null
        ? null
        : {
            'state': presence,
            'last_seen_at': lastSeen == null ? null : iso(lastSeen),
          },
  };
}

Map<String, dynamic> traffic(double usedGb, double totalGb,
        {bool exhausted = false}) =>
    trafficJson(
      total: (totalGb * kGb).round(),
      used: (usedGb * kGb).round(),
      exhausted: exhausted,
    );

/// The controllers on a [FakePortal], with a clock the test moves.
class UiHarness {
  UiHarness({FakePortal? portal, this.appVersion = '2.0.0'})
      : portal = portal ?? FakePortal() {
    storage = MacPoolStorage(secrets: secrets, cache: cache);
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
      openUrl: _open,
      now: now,
      newPkce: () => Pkce.fromVerifier('v' * 64),
    );
    machines = MachinesController(
        api: api, session: session, storage: storage, now: now);
    links = PortalLinks(api: api, session: session, openUrl: _open);
    purchases = TrafficPurchaseController(
        api: api,
        session: session,
        machines: machines,
        openUrl: _open,
        now: now);
    notifications =
        NotificationsController(api: api, session: session, now: now);
    preferences =
        MacPoolPreferences(store: cache, language: LanguageChoice.zh);
    outcomes = SessionOutcomeController(machines: machines, now: now);
  }

  Future<bool> _open(Uri u) async {
    opened.add(u);
    return openResult;
  }

  /// A Saturday afternoon, local time.
  static final t0 = DateTime(2026, 12, 19, 14, 30);

  final FakePortal portal;
  final String appVersion;
  final secrets = InMemorySecretStore();
  final cache = InMemoryCacheStore();
  late final MacPoolStorage storage;
  late final MacPoolApi api;
  late final SessionController session;
  late final MachinesController machines;
  late final PortalLinks links;
  late final TrafficPurchaseController purchases;
  late final NotificationsController notifications;
  late final MacPoolPreferences preferences;
  late final SessionOutcomeController outcomes;

  DateTime clock = t0;
  DateTime now() => clock;

  final opened = <Uri>[];
  bool openResult = true;

  // What the callbacks received.
  final connected = <String>[];
  final toggles = <(String, bool)>[];

  /// What "connect with a device code" received.
  final codeConnects = <String>[];
  /// What `onOpenUrl` received (downloads, source code).
  final downloads = <String>[];
  var portalOpened = 0;
  var networkSettingsOpened = 0;

  /// Whether the host offers network settings (the callback is non-null).
  bool networkSettings = false;

  /// The UI language set in the preferences.
  MacPoolLanguage get language =>
      preferences.languageFor(const Locale('en'));
  set language(MacPoolLanguage l) =>
      preferences.setLanguage(LanguageChoice.of(l));

  /// Run by [tearDown] first, e.g. to answer requests left pending.
  final cleanups = <void Function()>[];

  Future<void> storeToken() => secrets.write(StorageKeys.token, 'fake-token');

  /// The app. [brightness] non-null: that appearance is chosen in the
  /// preferences; null: they stay as they are (following the system).
  Widget app({
    Brightness? brightness,
    MacPoolFonts fonts = const MacPoolFonts(),
    Key? boundaryKey,
  }) {
    if (brightness != null) {
      preferences.setAppearance(brightness == Brightness.dark
          ? AppearanceChoice.dark
          : AppearanceChoice.light);
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      // Around the Navigator, so that dialogs are in the screenshots.
      builder: (context, child) =>
          RepaintBoundary(key: boundaryKey, child: child),
      home: MacPoolRemoteHome(
        session: session,
        machines: machines,
        purchases: purchases,
        notifications: notifications,
        preferences: preferences,
        rustDeskVersion: '1.5.5',
        fonts: fonts,
        now: now,
        portalLinks: links,
        onConnect: (o) => connected.add(o.id),
        onAccelerationConfirmed: (o, on) => toggles.add((o.id, on)),
        onOpenPortal: () => portalOpened++,
        onOpenUrl: downloads.add,
        onNetworkSettings:
            networkSettings ? () => networkSettingsOpened++ : null,
        outcomes: outcomes,
        deviceCode: DeviceCodeEntry(
          onConnect: codeConnects.add,
          inputFormatter: GroupDigitsFormatter(),
          formatId: groupDigits,
        ),
      ),
    );
  }

  /// Shows the app and runs [SessionController.start].
  Future<void> start(WidgetTester tester,
      {Brightness? brightness,
      MacPoolFonts fonts = const MacPoolFonts(),
      Key? boundaryKey}) async {
    await tester.pumpWidget(
        app(brightness: brightness, fonts: fonts, boundaryKey: boundaryKey));
    unawaited(session.start());
    await settle(tester);
  }

  /// Lets the fake portal answer and the UI rebuild. Never waits for
  /// spinners to stop.
  static Future<void> settle(WidgetTester tester, [int frames = 6]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump();
    }
  }

  /// Moves the clock and the tester's fake time together.
  Future<void> elapse(WidgetTester tester, Duration d) async {
    clock = clock.add(d);
    await tester.pump(d);
    await settle(tester);
  }

  /// Unmounts the app, then disposes the controllers (their timers).
  Future<void> tearDown(WidgetTester tester) async {
    for (final c in cleanups) {
      c();
    }
    await settle(tester);
    await tester.pumpWidget(const SizedBox());
    outcomes.dispose();
    links.dispose();
    purchases.dispose();
    notifications.dispose();
    machines.dispose();
    session.dispose();
    preferences.dispose();
    await tester.pump();
  }
}

/// Groups digits by three from the left as RustDesk's formatID does
/// (`862419305` -> `862 419 305`, `1234567890` -> `1 234 567 890`); anything
/// that is not only digits and spaces stays as it is. The host passes
/// RustDesk's own formatter, which the tests cannot import.
String groupDigits(String id) {
  final digits = id.replaceAll(RegExp(r'\s'), '');
  if (!RegExp(r'^[0-9]+$').hasMatch(digits)) return id;
  if (digits.length <= 3) return digits;
  final first = digits.length % 3 == 0 ? 3 : digits.length % 3;
  final parts = [digits.substring(0, first)];
  for (var i = first; i < digits.length; i += 3) {
    parts.add(digits.substring(i, i + 3));
  }
  return parts.join(' ');
}

/// [groupDigits] while typing (the caret goes to the end).
class GroupDigitsFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final text = groupDigits(newValue.text);
    return TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

/// A list with every card state, newest first as the portal sends it. The
/// first four look like the design's main view.
List<Map<String, dynamic>> mixedOrders(DateTime now) {
  DateTime at(int y, int m, int d, [int h = 18]) => DateTime(y, m, d, h);
  final hub = rdHubJson;
  return [
    uiOrder(
        id: 'MP-261218-8K2F',
        zh: '大存储版',
        en: 'High storage',
        expires: at(2027, 1, 18),
        hub: hub(traffic: traffic(62.8, 100))),
    uiOrder(
        id: 'MP-261208-3P7M',
        expires: at(2027, 1, 8),
        hub: hub(traffic: traffic(95.9, 100))),
    uiOrder(
        id: 'MP-261210-5X2A',
        expires: at(2026, 12, 30),
        hub: hub(on: false, traffic: null)),
    uiOrder(
        id: 'MP-261120-6N9D',
        expires: now.add(const Duration(hours: 27, minutes: 30)),
        hub: hub(traffic: traffic(23.5, 100))),
    uiOrder(
        id: 'MP-261201-7512',
        expires: at(2027, 1, 18),
        hub: hub(traffic: traffic(100, 100, exhausted: true))),
    uiOrder(
        id: 'MP-261215-8R13',
        termUnit: 'week',
        expires: at(2026, 12, 25),
        hub: hub(giftGb: 0, traffic: traffic(0, 0))),
    uiOrder(
        id: 'MP-261211-7515',
        expires: at(2027, 1, 18),
        hub: hub(settled: false, traffic: traffic(1.2, 100))),
    uiOrder(
        id: 'MP-261212-7516',
        expires: at(2027, 1, 18),
        hub: hub(on: false, settled: false, traffic: traffic(30, 100))),
    uiOrder(
        id: 'MP-261205-7514',
        expires: at(2027, 1, 18),
        withHub: false,
        presence: 'maybe_offline',
        lastSeen: now.subtract(const Duration(minutes: 12))),
    uiOrder(
        id: 'MP-261118-7518',
        state: 'grace',
        expires: at(2026, 12, 18),
        graceEnds: at(2026, 12, 21),
        // No packs are sold during the grace period (document section 7.3).
        hub: hub(traffic: traffic(62.8, 100), packs: const [])),
    uiOrder(
        id: 'MP-261125-7519',
        zh: '大存储版',
        en: 'High storage',
        expires: at(2027, 1, 25),
        ends: at(2026, 12, 27),
        hub: hub(traffic: null)),
    uiOrder(id: 'MP-261102-7522', moving: true, expires: at(2027, 1, 2)),
    uiOrder(
        id: 'MP-261103-7517',
        onHold: true,
        expires: at(2027, 1, 3),
        presence: null),
    uiOrder(
        id: 'MP-261104-7520',
        reconfiguring: true,
        reinstalling: true,
        withAccess: false,
        expires: at(2027, 1, 4),
        presence: null),
    uiOrder(
        id: 'MP-261105-7521', withAccess: false, expires: at(2027, 1, 5)),
    uiOrder(
        id: 'MP-261218-7523',
        state: 'queued',
        withAccess: false,
        withHub: false,
        presence: null),
    uiOrder(
        id: 'MP-261219-7524',
        state: 'provisioning',
        withAccess: false,
        withHub: false,
        presence: null),
    uiOrder(
        id: 'MP-261219-7529',
        state: 'pending_payment',
        withAccess: false,
        withHub: false,
        presence: null),
    uiOrder(
        id: 'MP-261106-7530',
        state: 'migrating',
        withAccess: false,
        withHub: false,
        presence: null),
    uiOrder(
        id: 'MP-261001-7525',
        state: 'ended',
        expires: at(2026, 11, 30),
        withAccess: false,
        withHub: false,
        presence: null),
    uiOrder(
        id: 'MP-261002-7526',
        state: 'cancelled',
        withAccess: false,
        withHub: false,
        presence: null),
    uiOrder(
        id: 'MP-261003-7527',
        state: 'refund_pending',
        withAccess: false,
        withHub: false,
        presence: null),
  ];
}

/// The [MachineStatus] each order of [mixedOrders] must map to.
const mixedStatuses = {
  'MP-261218-8K2F': MachineStatus.canConnect,
  'MP-261208-3P7M': MachineStatus.canConnect,
  'MP-261210-5X2A': MachineStatus.accelerationOff,
  'MP-261120-6N9D': MachineStatus.canConnect,
  'MP-261201-7512': MachineStatus.trafficExhausted,
  'MP-261215-8R13': MachineStatus.trafficExhausted,
  'MP-261211-7515': MachineStatus.switchingOn,
  'MP-261212-7516': MachineStatus.switchingOff,
  'MP-261205-7514': MachineStatus.noAcceleration,
  'MP-261118-7518': MachineStatus.canConnect,
  'MP-261125-7519': MachineStatus.canConnect,
  'MP-261102-7522': MachineStatus.moving,
  'MP-261103-7517': MachineStatus.onHold,
  'MP-261104-7520': MachineStatus.reconfiguring,
  'MP-261105-7521': MachineStatus.noAccess,
  'MP-261218-7523': MachineStatus.queued,
  'MP-261219-7524': MachineStatus.provisioning,
  'MP-261219-7529': MachineStatus.notAMachine,
  'MP-261106-7530': MachineStatus.unknownState,
  'MP-261001-7525': MachineStatus.history,
  'MP-261002-7526': MachineStatus.history,
  'MP-261003-7527': MachineStatus.history,
};

/// A signed-in harness whose list is [orders].
Future<UiHarness> signedIn(
  WidgetTester tester, {
  List<Map<String, dynamic>>? orders,
  Brightness? brightness,
  MacPoolFonts fonts = const MacPoolFonts(),
  Key? boundaryKey,
  MacPoolLanguage language = MacPoolLanguage.zh,
  void Function(FakePortal portal)? configure,
  bool networkSettings = false,
}) async {
  final h = UiHarness();
  h.networkSettings = networkSettings;
  h.language = language;
  h.portal.standard(orders: orders ?? mixedOrders(UiHarness.t0));
  h.portal.json('GET /api/me', meJson(displayName: 'Demo'));
  configure?.call(h.portal);
  await h.storeToken();
  await h.start(tester,
      brightness: brightness, fonts: fonts, boundaryKey: boundaryKey);
  return h;
}

/// A signed-out harness.
Future<UiHarness> signedOut(
  WidgetTester tester, {
  Brightness? brightness,
  MacPoolFonts fonts = const MacPoolFonts(),
  Key? boundaryKey,
  MacPoolLanguage language = MacPoolLanguage.zh,
  void Function(FakePortal portal)? configure,
}) async {
  final h = UiHarness();
  h.language = language;
  h.portal.standard();
  configure?.call(h.portal);
  await h.start(tester,
      brightness: brightness, fonts: fonts, boundaryKey: boundaryKey);
  return h;
}

/// The design's window size for widget tests.
Future<void> useWindow(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

/// A notification shaped like the portal's, [ago] before the harness's
/// clock.
Map<String, dynamic> notificationJson(int id, String kind,
        {bool read = false,
        Map<String, dynamic>? data,
        Duration ago = const Duration(minutes: 5)}) =>
    {
      'id': id,
      'kind': kind,
      'data': data ?? {'order_id': 'MP-A'},
      'created_at': iso(UiHarness.t0.subtract(ago)),
      'read': read,
    };

/// Today, yesterday and earlier; one of a kind the client does not know.
List<Map<String, dynamic>> sampleNotifications() => [
      notificationJson(5, 'order_delivered'),
      notificationJson(4, 'rd_traffic_low',
          ago: const Duration(minutes: 36),
          data: {
            'order_id': 'MP-A',
            'used_bytes': 82 * kGb,
            'total_bytes': 100 * kGb,
          }),
      notificationJson(3, 'invoice_paid',
          ago: const Duration(hours: 2), data: {'amount': 1}),
      notificationJson(2, 'rd_traffic_out',
          read: true,
          ago: const Duration(hours: 20),
          data: {'order_id': 'MP-A', 'used_bytes': 1, 'total_bytes': 1}),
      notificationJson(1, 'client_signed_in',
          read: true,
          ago: const Duration(days: 5),
          data: {'device_name': 'Test-PC', 'platform': 'macOS', 'version': '2.0.0'}),
    ];
