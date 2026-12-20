import 'package:flutter/material.dart' show Brightness;
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'app.dart';
import 'device_code.dart';
import 'layout.dart';
import 'mobile/mobile_home.dart';
import 'preferences.dart';
import 'theme.dart';

// One widget for a host that runs on phones and tablets: the phone layout
// (MacPoolRemoteMobileHome) on phones, the desktop layout
// (MacPoolRemoteHome) with touch-sized controls on tablets.

/// Picks the phone or the desktop screens by the space available: the
/// desktop's when the window is at least [desktopMinWidth] wide and its
/// shorter side at least [desktopMinShortestSide] (a tablet, or a large
/// window), else the phone's. A phone turned on its side stays on the
/// phone's screens. The inputs are those of [MacPoolRemoteMobileHome].
///
/// Switching between the two (a tablet turned from landscape to portrait)
/// starts the new one on its first page; the controllers keep their state.
class MacPoolRemoteAdaptiveHome extends StatelessWidget {
  const MacPoolRemoteAdaptiveHome({
    super.key,
    required this.session,
    required this.machines,
    required this.purchases,
    required this.notifications,
    required this.portalLinks,
    required this.preferences,
    required this.rustDeskVersion,
    required this.onConnect,
    required this.onOpenPortal,
    required this.onOpenUrl,
    this.onAccelerationConfirmed,
    this.onOpenHelp,
    this.onNetworkSettings,
    this.outcomes,
    this.deviceCode,
    this.fonts = const MacPoolFonts(),
    this.now,
    this.onBackAtRoot,
    this.mobileKey,
    this.desktopMinWidth = 840,
    this.desktopMinShortestSide = 600,
  });

  final SessionController session;
  final MachinesController machines;
  final TrafficPurchaseController purchases;
  final NotificationsController notifications;
  final PortalLinks portalLinks;
  final MacPoolPreferences preferences;
  final String rustDeskVersion;
  final void Function(Order order) onConnect;
  final VoidCallback onOpenPortal;
  final void Function(String url) onOpenUrl;
  final void Function(Order order, bool on)? onAccelerationConfirmed;
  final VoidCallback? onOpenHelp;
  final VoidCallback? onNetworkSettings;
  final SessionOutcomeController? outcomes;
  final DeviceCodeEntry? deviceCode;
  final MacPoolFonts fonts;
  final DateTime Function()? now;

  /// See [MacPoolRemoteMobileHome.onBackAtRoot]. The desktop screens leave
  /// the system back button to the enclosing route.
  final VoidCallback? onBackAtRoot;

  /// The key of the phone screens, for
  /// [MacPoolRemoteMobileHomeState.handleBack].
  final GlobalKey<MacPoolRemoteMobileHomeState>? mobileKey;

  final double desktopMinWidth;
  final double desktopMinShortestSide;

  /// Whether a window of [size] gets the desktop's screens.
  bool usesDesktop(Size size) =>
      size.width >= desktopMinWidth &&
      size.shortestSide >= desktopMinShortestSide;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (!usesDesktop(c.biggest)) {
        return MacPoolRemoteMobileHome(
          key: mobileKey,
          session: session,
          machines: machines,
          purchases: purchases,
          notifications: notifications,
          portalLinks: portalLinks,
          preferences: preferences,
          rustDeskVersion: rustDeskVersion,
          onConnect: onConnect,
          onOpenPortal: onOpenPortal,
          onOpenUrl: onOpenUrl,
          onAccelerationConfirmed: onAccelerationConfirmed,
          onOpenHelp: onOpenHelp,
          onNetworkSettings: onNetworkSettings,
          outcomes: outcomes,
          deviceCode: deviceCode,
          fonts: fonts,
          now: now,
          onBackAtRoot: onBackAtRoot,
        );
      }
      final safe = MediaQuery.paddingOf(context);
      // The status bar over the sidebar's top (its room for the window's
      // controls on the desktop); the other edges clear of the cut-outs
      // and the gesture bar.
      final platform = MediaQuery.platformBrightnessOf(context);
      return MacPoolLayoutScope(
        layout: MacPoolLayout.tablet,
        child: ListenableBuilder(
          listenable: preferences,
          builder: (context, child) => ColoredBox(
            color: preferences.brightnessFor(platform) == Brightness.dark
                ? MacPoolTokens.dark.page
                : MacPoolTokens.light.page,
            child: child,
          ),
          child: Padding(
          padding: EdgeInsets.only(
              left: safe.left, right: safe.right, bottom: safe.bottom),
          child: MacPoolRemoteHome(
            key: const ValueKey('macpool-adaptive-desktop'),
            session: session,
            machines: machines,
            purchases: purchases,
            notifications: notifications,
            portalLinks: portalLinks,
            preferences: preferences,
            rustDeskVersion: rustDeskVersion,
            onConnect: onConnect,
            onOpenPortal: onOpenPortal,
            onOpenUrl: onOpenUrl,
            onAccelerationConfirmed: onAccelerationConfirmed,
            onOpenHelp: onOpenHelp,
            onNetworkSettings: onNetworkSettings,
            outcomes: outcomes,
            deviceCode: deviceCode,
            fonts: fonts,
            now: now,
            topInset: safe.top,
          ),
        ),
        ),
      );
    });
  }
}
