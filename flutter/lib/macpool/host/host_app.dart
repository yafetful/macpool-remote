// Builds the MacPool state for the RustDesk app: the API client, storage
// and controllers, once per process, plus what happens on a link, a
// "Connect" click, a session window's report or a change of the foreground
// state. Imports RustDesk code only through rustdesk_bridge.dart.

import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_hbb/macpool/ui/ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'android_channel.dart';
import 'app_info.dart';
import 'connect_request.dart';
import 'file_stores.dart';
import 'links.dart';
import 'macos_keychain.dart';
import 'rustdesk_bridge.dart';
import 'session_events.dart';
import 'windows_dpapi.dart';

/// Timeout of every request this app sends to the portal (the API layer's
/// default is 30 seconds). Most requests are the periodic refresh of the
/// machine list; while the portal is unreachable, each failed attempt
/// waits this long before the list is marked stale and the backoff starts,
/// so it is kept short.
const kMacPoolRequestTimeout = Duration(seconds: 15);

/// The directory for MacPool's own files: `<app support>/macpool`
/// (macOS: ~/Library/Application Support/io.macpool.remote/macpool;
/// Windows: %APPDATA%\MacPool\MacPool Remote\macpool, from the exe's
/// company and product names; Android: the app's private files/macpool,
/// left out of backups and device transfers by the manifest).
Future<Directory> _macPoolDirectory() async =>
    Directory(p.join((await getApplicationSupportDirectory()).path, 'macpool'));

/// The secret store of this platform: the login keychain on macOS, DPAPI
/// files on Windows, Android Keystore-encrypted files on Android. Elsewhere
/// (not a target of MacPool Remote) memory only.
SecretStore platformSecretStore() {
  if (Platform.isMacOS) return KeychainSecretStore();
  if (Platform.isAndroid) return AndroidKeystoreSecretStore();
  if (Platform.isWindows) {
    return EncryptedFileSecretStore(
      () async => Directory(p.join((await _macPoolDirectory()).path, 'secrets')),
      const DpapiCipher(),
    );
  }
  return InMemorySecretStore();
}

/// The non-secret store: one JSON file.
CacheStore platformCacheStore() => FileCacheStore(
    () async => File(p.join((await _macPoolDirectory()).path, 'cache.json')));

/// Opens [url] in the system browser through url_launcher, the launcher the
/// RustDesk app already uses. False when it could not be opened.
Future<bool> openInBrowser(Uri url) async {
  try {
    return await launchUrl(url, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// The MacPool state of this process.
class MacPoolHost {
  MacPoolHost._({
    required this.api,
    required this.storage,
    required this.session,
    required this.machines,
    required this.purchases,
    required this.notifications,
    required this.portalLinks,
    required this.preferences,
    required this.outcomes,
  });

  factory MacPoolHost._create({String? deviceName}) {
    final os = Platform.operatingSystem;
    final api = MacPoolApi(
      userAgent: buildUserAgent(
        version: kMacPoolAppVersion,
        system: systemNameFor(os),
        arch: archFor(Abi.current()),
      ),
      timeout: kMacPoolRequestTimeout,
    );
    final cache = platformCacheStore();
    final storage =
        MacPoolStorage(secrets: platformSecretStore(), cache: cache);
    final session = SessionController(
      api: api,
      storage: storage,
      appVersion: kMacPoolAppVersion,
      deviceName: deviceName ?? deviceNameFromHostname(Platform.localHostname),
      platform: clientPlatformFor(os),
      openUrl: openInBrowser,
    );
    final machines =
        MachinesController(api: api, session: session, storage: storage);
    return MacPoolHost._(
      api: api,
      storage: storage,
      session: session,
      machines: machines,
      purchases: TrafficPurchaseController(
          api: api, session: session, machines: machines, openUrl: openInBrowser),
      notifications: NotificationsController(api: api, session: session),
      portalLinks:
          PortalLinks(api: api, session: session, openUrl: openInBrowser),
      preferences: MacPoolPreferences(store: cache),
      outcomes: SessionOutcomeController(machines: machines),
    );
  }

  static MacPoolHost? _instance;

  /// The one instance of this process, created on first use. It lives as
  /// long as the process: the main window is hidden, never destroyed,
  /// while the app runs.
  static MacPoolHost get instance => _instance ??= MacPoolHost._create();

  /// The instance, created with the device name [deviceName] gives (null:
  /// the host name). For Android, whose host name says nothing ("localhost")
  /// and whose device name can only be read asynchronously.
  static Future<MacPoolHost> prepare(
      {required Future<String?> Function() deviceName}) async {
    final existing = _instance;
    if (existing != null) return existing;
    final name = await deviceName();
    return _instance ??= MacPoolHost._create(deviceName: name);
  }

  final MacPoolApi api;
  final MacPoolStorage storage;
  final SessionController session;
  final MachinesController machines;
  final TrafficPurchaseController purchases;
  final NotificationsController notifications;
  final PortalLinks portalLinks;
  final MacPoolPreferences preferences;

  /// What to tell the customer when a session could not connect or ended
  /// unexpectedly, from the session windows' reports.
  final SessionOutcomeController outcomes;

  /// The RustDesk version for About; empty until read.
  final rustDeskVersion = ValueNotifier<String>('');

  bool _started = false;

  /// Restores the session and the preferences, reads the RustDesk version.
  /// Call once the home is mounted; later calls do nothing.
  void start() {
    if (_started) return;
    _started = true;
    unawaited(preferences.load());
    unawaited(session.start());
    unawaited(() async {
      try {
        rustDeskVersion.value = await readRustDeskVersion();
      } catch (_) {
        // About then shows no RustDesk version.
      }
    }());
  }

  /// "Connect": opens RustDesk's session window for [order], if MacPool
  /// Remote may connect to it at all (connectRequestFor). The password is
  /// not remembered by RustDesk (openRemoteSession). [open] starts the
  /// session instead of the desktop's openRemoteSession (Android:
  /// openMobileRemoteSession, which needs the caller's BuildContext).
  Future<void> connect(Order order,
      {Future<void> Function(MacPoolConnectRequest request)? open}) async {
    final request = connectRequestFor(order);
    if (request == null) return;
    outcomes.sessionStarted(request.peerId, orderId: order.id);
    await (open ?? openRemoteSession)(request);
  }

  /// "Connect with a device code": [code] as typed; only digits (and
  /// spaces) are accepted (checkDeviceCode). [open] starts the session
  /// (openDeviceCodeSession, which needs the caller's BuildContext).
  Future<void> connectByCode(
      String code, Future<void> Function(String id) open) async {
    final id = checkDeviceCode(code).id;
    if (id == null) return;
    outcomes.sessionStarted(id);
    await open(id);
  }

  /// A call from a session window that upstream's handler does not know
  /// (MainWindowHooks.onSessionEvent). Session reports go to [outcomes];
  /// when one makes an outcome visible, the main window comes to the
  /// front.
  Future<dynamic> handleSessionCall(
      String method, dynamic arguments, int fromWindowId) async {
    final event = decodeSessionEvent(method, arguments);
    if (event == null) return null;
    // Android: the report comes from the session page in the same window,
    // which is closing; the home is underneath, nothing to bring forward.
    if (outcomes.handle(event) && !Platform.isAndroid) {
      mainWindowToFrontForSession();
    }
    return null;
  }

  /// "Rent a Mac" / "Choose a plan".
  void openPortal() => unawaited(portalLinks.open(WebPaths.newOrder));

  /// A link of this app's scheme (from RustDesk's handleUriLink()).
  void handleLink(MacPoolLink link) {
    // Android: the system has already brought the app forward to deliver
    // the link (MainActivity is singleTask).
    if (!Platform.isAndroid) unawaited(mainWindowToFront());
    switch (link) {
      case MacPoolLink.signedIn:
        unawaited(session.checkNow());
      case MacPoolLink.paid:
        recheckPayments();
      case MacPoolLink.other:
        break;
    }
  }

  /// Reads every payment that is being waited for (or timed out) at once,
  /// and the machine list.
  void recheckPayments() {
    for (final entry in machines.entries) {
      final id = entry.order.id;
      final phase = purchases.purchase(id)?.phase;
      if (phase == PurchasePhase.waiting || phase == PurchasePhase.timedOut) {
        unawaited(purchases.checkNow(id));
      }
    }
    unawaited(machines.refresh());
  }

  /// The home's foreground state (ForegroundTracker on desktop,
  /// MobileForegroundTracker on Android).
  void setForeground(bool active) => machines.setActive(active);
}
