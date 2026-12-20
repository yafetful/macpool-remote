// The MacPool home as the Android app's home. The rebrand puts
// MacPoolMobileHostHome where upstream's App (main.dart) had the mobile
// HomePage (its connection, address book, screen sharing and settings
// tabs). runMobileApp(), the app's MaterialApp and RustDesk's mobile
// session page stay upstream's; this widget gives the phone screens what
// they expect from their host (client/README.md, "Phone layout").

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/ui/ui.dart';

import 'android_channel.dart';
import 'foreground.dart';
import 'host_app.dart';
import 'links.dart';
import 'rustdesk_bridge.dart';
import 'session_events.dart';
import 'session_report.dart';

class MacPoolMobileHostHome extends StatefulWidget {
  const MacPoolMobileHostHome({super.key});

  @override
  State<MacPoolMobileHostHome> createState() => _MacPoolMobileHostHomeState();
}

class _MacPoolMobileHostHomeState extends State<MacPoolMobileHostHome>
    with WidgetsBindingObserver {
  static const _android = MacPoolAndroidApp();

  MacPoolHost? _host;
  StreamSubscription? _links;
  late final MobileForegroundTracker _foreground = MobileForegroundTracker(
    onChanged: (active) => _host?.setForeground(active),
    lifecycle: WidgetsBinding.instance.lifecycleState,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _drawEdgeToEdge();
    MacPoolSessionReport.afterSessionPage = _drawEdgeToEdge;
    // The device name for the portal is read from the native side first.
    unawaited(MacPoolHost.prepare(deviceName: _android.deviceName).then((host) {
      if (!mounted) return;
      _attach(host);
      setState(() => _host = host);
    }));
  }

  void _attach(MacPoolHost host) {
    MacPoolLinks.handler = host.handleLink;
    MacPoolSessionReport.localSink = _onSessionReport;
    _links = listenAppLinks();
    host.setForeground(_foreground.active);
    host.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _links?.cancel();
    final host = _host;
    if (host != null && MacPoolLinks.handler == host.handleLink) {
      MacPoolLinks.handler = null;
    }
    if (MacPoolSessionReport.localSink == _onSessionReport) {
      MacPoolSessionReport.localSink = null;
    }
    if (MacPoolSessionReport.afterSessionPage == _drawEdgeToEdge) {
      MacPoolSessionReport.afterSessionPage = null;
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _foreground.lifecycle(state);

  /// The phone screens draw behind the status bar and the navigation bar
  /// and keep their content clear of both with MediaQuery's padding.
  /// Android 10 and later; earlier versions ignore it and keep the bars
  /// outside the app. Again after every session page, which hides the bars
  /// while it runs and shows them again (not edge to edge) on its way out.
  void _drawEdgeToEdge() =>
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));

  /// A report of the session page (session_report.dart): to the outcome
  /// controller, as on desktop; the end of the page also uncovers the home.
  /// Handled in a microtask: the end is reported from the page's dispose,
  /// while the framework unmounts it, where the home must not rebuild yet.
  void _onSessionReport(Map<String, Object?> report) => scheduleMicrotask(() {
        final host = _host;
        if (host == null || !mounted) return;
        unawaited(
            host.handleSessionCall(kMacPoolSessionEventMethod, report, 0));
        if (report['kind'] == 'closed') _foreground.sessionClosed();
      });

  /// Runs [open], which pushes RustDesk's session page over the home.
  Future<void> _openSession(Future<void> Function() open) async {
    _foreground.sessionOpened();
    try {
      await open();
    } catch (e) {
      _foreground.sessionClosed();
      debugPrint('[MacPool] could not open the session page: $e');
    }
  }

  /// Back at the root of the machines tab: to the background, as Android
  /// apps do (the app keeps its state).
  void _toBackground() => unawaited(_android.moveTaskToBack());

  @override
  Widget build(BuildContext context) {
    final host = _host;
    final platformBrightness = MediaQuery.platformBrightnessOf(context);
    if (host == null) {
      // A few milliseconds until the device name is read: the page colour.
      return ColoredBox(
          color: platformBrightness == Brightness.dark
              ? MacPoolTokens.dark.page
              : MacPoolTokens.light.page);
    }
    // Upstream's App pins the text scale to 1.0 for its own pages on
    // Android; the MacPool screens are laid out for the system's text size.
    final media = MediaQuery.of(context)
        .copyWith(textScaler: MediaQueryData.fromView(View.of(context)).textScaler);
    final home = ValueListenableBuilder<String>(
      valueListenable: host.rustDeskVersion,
      builder: (context, rustDeskVersion, _) {
        final adaptive = MacPoolRemoteAdaptiveHome(
          session: host.session,
          machines: host.machines,
          purchases: host.purchases,
          notifications: host.notifications,
          portalLinks: host.portalLinks,
          preferences: host.preferences,
          rustDeskVersion: rustDeskVersion,
          onConnect: (order) => _openOrder(host, order),
          onOpenPortal: host.openPortal,
          onOpenUrl: (url) {
            final uri = Uri.tryParse(url);
            if (uri != null) openInBrowser(uri);
          },
          onNetworkSettings: openRustDeskProxySettings,
          outcomes: host.outcomes,
          deviceCode: DeviceCodeEntry(
            onConnect: (id) => host.connectByCode(
                id,
                (id) => _openSession(
                    () => openDeviceCodeSession(this.context, id))),
            // RustDesk's own ID formatting (groups of three digits).
            inputFormatter: IDTextInputFormatter(),
            formatId: formatID,
          ),
          onBackAtRoot: _toBackground,
        );
        if (!adaptive.usesDesktop(MediaQuery.sizeOf(context))) return adaptive;
        // The tablet layout (desktop screens) leaves the back button to the
        // route, and the status bar icons to its host: at the root, back
        // goes to the background too; the icons follow the appearance.
        final dark = host.preferences.brightnessFor(platformBrightness) ==
            Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(statusBarColor: const Color(0x00000000)),
          child: PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _toBackground();
            },
            child: adaptive,
          ),
        );
      },
    );
    return MediaQuery(
      data: media,
      child: ListenableBuilder(
        listenable: host.preferences,
        // Material's own texts (text selection, pull to refresh) in the
        // language the customer chose in the app, not only the system's.
        builder: (context, child) => Localizations.override(
          context: context,
          locale: host.preferences.languageFor(
                      WidgetsBinding.instance.platformDispatcher.locale) ==
                  MacPoolLanguage.zh
              ? const Locale('zh', 'CN')
              : const Locale('en'),
          child: child,
        ),
        child: home,
      ),
    );
  }

  void _openOrder(MacPoolHost host, Order order) => unawaited(host.connect(order,
      open: (request) =>
          _openSession(() => openMobileRemoteSession(context, request))));
}
