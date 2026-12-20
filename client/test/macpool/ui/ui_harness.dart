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

  /// What the phone's `onBackAtRoot` was called (null: not passed).
  var backAtRoot = 0;
  bool passBackAtRoot = false;

  /// The phone screens' state, for [MacPoolRemoteMobileHomeState.handleBack].
  final mobileKey = GlobalKey<MacPoolRemoteMobileHomeState>();

  /// The app. [brightness] non-null: that appearance is chosen in the
  /// preferences; null: they stay as they are (following the system).
  /// [mobile]: the phone screens ([MacPoolRemoteMobileHome]); [adaptive]:
  /// [MacPoolRemoteAdaptiveHome]. [frame]: draws something around the app
  /// over the safe areas (screenshots).
  Widget app({
    Brightness? brightness,
    MacPoolFonts fonts = const MacPoolFonts(),
    Key? boundaryKey,
    bool mobile = false,
    bool adaptive = false,
    Widget Function(BuildContext context, Widget child)? frame,
  }) {
    if (brightness != null) {
      preferences.setAppearance(brightness == Brightness.dark
          ? AppearanceChoice.dark
          : AppearanceChoice.light);
    }
    final deviceCode = DeviceCodeEntry(
      onConnect: codeConnects.add,
      inputFormatter: GroupDigitsFormatter(),
      formatId: groupDigits,
    );
    final Widget home;
    if (mobile || adaptive) {
      final backAtRoot = passBackAtRoot ? () => this.backAtRoot++ : null;
      void network() => networkSettingsOpened++;
      home = adaptive
          ? MacPoolRemoteAdaptiveHome(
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
              onNetworkSettings: networkSettings ? network : null,
              outcomes: outcomes,
              deviceCode: deviceCode,
              onBackAtRoot: backAtRoot,
              mobileKey: mobileKey,
            )
          : MacPoolRemoteMobileHome(
              key: mobileKey,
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
              onNetworkSettings: networkSettings ? network : null,
              outcomes: outcomes,
              deviceCode: deviceCode,
              onBackAtRoot: backAtRoot,
            );
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        builder: (context, child) => RepaintBoundary(
            key: boundaryKey,
            child: frame == null ? child! : frame(context, child!)),
        home: home,
      );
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
      Key? boundaryKey,
      bool mobile = false,
      bool adaptive = false,
      Widget Function(BuildContext context, Widget child)? frame}) async {
    await tester.pumpWidget(app(
        brightness: brightness,
        fonts: fonts,
        boundaryKey: boundaryKey,
        mobile: mobile,
        adaptive: adaptive,
        frame: frame));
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
        id: '167532d5-5f78-41bb-a418-7a3a2223ec5a',
        zh: '大存储版',
        en: 'High storage',
        expires: at(2027, 1, 18),
        hub: hub(traffic: traffic(62.8, 100))),
    // No `plan_name`: the name comes from the portal's fixed table for
    // `standard` (planDisplayName).
    uiOrder(
        id: 'c30c88b7-cf10-46ba-a438-01335e314ed9',
        expires: at(2027, 1, 8),
        hub: hub(traffic: traffic(95.9, 100)))
      ..['plan'] = 'standard'
      ..['plan_name'] = null,
    uiOrder(
        id: '584e89d8-81a2-4439-abac-709ef47c1d79',
        expires: at(2026, 12, 30),
        hub: hub(on: false, traffic: null)),
    uiOrder(
        id: '41c4d53f-daaa-47b9-a8db-0d0805705267',
        expires: now.add(const Duration(hours: 27, minutes: 30)),
        hub: hub(traffic: traffic(23.5, 100))),
    uiOrder(
        id: 'f9200f54-d0e3-477d-ae6e-e7dd1fb35743',
        expires: at(2027, 1, 18),
        hub: hub(traffic: traffic(100, 100, exhausted: true))),
    uiOrder(
        id: 'a468b7f5-d775-4871-a632-581e43c51c89',
        termUnit: 'week',
        expires: at(2026, 12, 25),
        hub: hub(giftGb: 0, traffic: traffic(0, 0))),
    uiOrder(
        id: '70f8aca7-569c-490a-a259-1f3d72633190',
        expires: at(2027, 1, 18),
        hub: hub(settled: false, traffic: traffic(1.2, 100))),
    uiOrder(
        id: '38b8e8dd-6d07-4d4b-aeaf-f3decadd6fbf',
        expires: at(2027, 1, 18),
        hub: hub(on: false, settled: false, traffic: traffic(30, 100))),
    uiOrder(
        id: '854d2655-4162-409e-a406-471884cb6ea4',
        expires: at(2027, 1, 18),
        withHub: false,
        presence: 'maybe_offline',
        lastSeen: now.subtract(const Duration(minutes: 12))),
    uiOrder(
        id: '4b4bb90e-3fa5-4927-a322-a2567850571b',
        state: 'grace',
        expires: at(2026, 12, 18),
        graceEnds: at(2026, 12, 21),
        // No packs are sold during the grace period (document section 7.3).
        hub: hub(traffic: traffic(62.8, 100), packs: const [])),
    uiOrder(
        id: 'e45657b1-0168-4b1e-a099-aec74ff39a5e',
        zh: '大存储版',
        en: 'High storage',
        expires: at(2027, 1, 25),
        ends: at(2026, 12, 27),
        hub: hub(traffic: null)),
    uiOrder(id: '5596fdaa-ec28-460f-adbb-d6b61951a157', moving: true, expires: at(2027, 1, 2)),
    uiOrder(
        id: '5419e895-db16-466b-a098-5ca4618edf41',
        onHold: true,
        expires: at(2027, 1, 3),
        presence: null),
    uiOrder(
        id: '5ae81277-50ea-441d-a235-89ed9b3fe95e',
        reconfiguring: true,
        reinstalling: true,
        withAccess: false,
        expires: at(2027, 1, 4),
        presence: null),
    uiOrder(
        id: 'f3a0c6b4-608f-405a-a6e3-4e7b439cc148', withAccess: false, expires: at(2027, 1, 5)),
    uiOrder(
        id: '289ca190-af7b-4e5e-a0f4-80bc0c9b6e3e',
        state: 'queued',
        withAccess: false,
        withHub: false,
        presence: null),
    uiOrder(
        id: '1d93f1f3-8644-4507-a6b9-26df095761ca',
        state: 'provisioning',
        withAccess: false,
        withHub: false,
        presence: null),
    uiOrder(
        id: '9af9538d-cb46-460e-ad33-0437dce0c623',
        state: 'pending_payment',
        withAccess: false,
        withHub: false,
        presence: null),
    uiOrder(
        id: '5f250a0d-6def-4113-a27b-3be317aff42d',
        state: 'migrating',
        withAccess: false,
        withHub: false,
        presence: null),
    uiOrder(
        id: '1731d9fc-dd30-4641-a3af-7845289899b5',
        state: 'ended',
        expires: at(2026, 11, 30),
        withAccess: false,
        withHub: false,
        presence: null),
    uiOrder(
        id: 'ade9f3c2-9d14-4266-aad2-62ff16596cd8',
        state: 'cancelled',
        withAccess: false,
        withHub: false,
        presence: null),
    uiOrder(
        id: '55f1b596-f22e-4c9d-a9fe-196aca31e132',
        state: 'refund_pending',
        withAccess: false,
        withHub: false,
        presence: null),
  ];
}

/// The [MachineStatus] each order of [mixedOrders] must map to.
const mixedStatuses = {
  '167532d5-5f78-41bb-a418-7a3a2223ec5a': MachineStatus.canConnect,
  'c30c88b7-cf10-46ba-a438-01335e314ed9': MachineStatus.canConnect,
  '584e89d8-81a2-4439-abac-709ef47c1d79': MachineStatus.accelerationOff,
  '41c4d53f-daaa-47b9-a8db-0d0805705267': MachineStatus.canConnect,
  'f9200f54-d0e3-477d-ae6e-e7dd1fb35743': MachineStatus.trafficExhausted,
  'a468b7f5-d775-4871-a632-581e43c51c89': MachineStatus.trafficExhausted,
  '70f8aca7-569c-490a-a259-1f3d72633190': MachineStatus.switchingOn,
  '38b8e8dd-6d07-4d4b-aeaf-f3decadd6fbf': MachineStatus.switchingOff,
  '854d2655-4162-409e-a406-471884cb6ea4': MachineStatus.noAcceleration,
  '4b4bb90e-3fa5-4927-a322-a2567850571b': MachineStatus.canConnect,
  'e45657b1-0168-4b1e-a099-aec74ff39a5e': MachineStatus.canConnect,
  '5596fdaa-ec28-460f-adbb-d6b61951a157': MachineStatus.moving,
  '5419e895-db16-466b-a098-5ca4618edf41': MachineStatus.onHold,
  '5ae81277-50ea-441d-a235-89ed9b3fe95e': MachineStatus.reconfiguring,
  'f3a0c6b4-608f-405a-a6e3-4e7b439cc148': MachineStatus.noAccess,
  '289ca190-af7b-4e5e-a0f4-80bc0c9b6e3e': MachineStatus.queued,
  '1d93f1f3-8644-4507-a6b9-26df095761ca': MachineStatus.provisioning,
  '9af9538d-cb46-460e-ad33-0437dce0c623': MachineStatus.notAMachine,
  '5f250a0d-6def-4113-a27b-3be317aff42d': MachineStatus.unknownState,
  '1731d9fc-dd30-4641-a3af-7845289899b5': MachineStatus.history,
  'ade9f3c2-9d14-4266-aad2-62ff16596cd8': MachineStatus.history,
  '55f1b596-f22e-4c9d-a9fe-196aca31e132': MachineStatus.history,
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
  bool mobile = false,
  bool adaptive = false,
  bool backAtRoot = false,
  Widget Function(BuildContext context, Widget child)? frame,
}) async {
  final h = UiHarness();
  h.networkSettings = networkSettings;
  h.passBackAtRoot = backAtRoot;
  h.language = language;
  h.portal.standard(orders: orders ?? mixedOrders(UiHarness.t0));
  h.portal.json('GET /api/me', meJson(displayName: 'Demo'));
  configure?.call(h.portal);
  await h.storeToken();
  await h.start(tester,
      brightness: brightness,
      fonts: fonts,
      boundaryKey: boundaryKey,
      mobile: mobile,
      adaptive: adaptive,
      frame: frame);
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
  bool mobile = false,
  Widget Function(BuildContext context, Widget child)? frame,
}) async {
  final h = UiHarness();
  h.language = language;
  h.portal.standard();
  configure?.call(h.portal);
  await h.start(tester,
      brightness: brightness,
      fonts: fonts,
      boundaryKey: boundaryKey,
      mobile: mobile,
      frame: frame);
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
      'data': data ?? {'order_id': '74de2e37-b1cd-4698-a171-5f478452096f'},
      'created_at': iso(UiHarness.t0.subtract(ago)),
      'read': read,
    };

/// Today, yesterday and earlier; one of a kind the client does not know.
List<Map<String, dynamic>> sampleNotifications() => [
      notificationJson(5, 'order_delivered'),
      notificationJson(4, 'rd_traffic_low',
          ago: const Duration(minutes: 36),
          data: {
            'order_id': '74de2e37-b1cd-4698-a171-5f478452096f',
            'used_bytes': 82 * kGb,
            'total_bytes': 100 * kGb,
          }),
      notificationJson(3, 'invoice_paid',
          ago: const Duration(hours: 2), data: {'amount': 1}),
      notificationJson(2, 'rd_traffic_out',
          read: true,
          ago: const Duration(hours: 20),
          data: {'order_id': '74de2e37-b1cd-4698-a171-5f478452096f', 'used_bytes': 1, 'total_bytes': 1}),
      notificationJson(1, 'client_signed_in',
          read: true,
          ago: const Duration(days: 5),
          data: {'device_name': 'Test-PC', 'platform': 'macOS', 'version': '2.0.0'}),
    ];
