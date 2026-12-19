import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'machine_list.dart';
import 'shell.dart';
import 'sign_in.dart';
import 'startup.dart';
import 'strings.dart';
import 'theme.dart';

// The root of the MacPool UI: picks the splash, the "update required"
// screen, the sign-in screen or the signed-in shell from the session.

/// The MacPool screens for a [SessionController] and a
/// [MachinesController]. Mount it below a [MaterialApp] (or any widget that
/// provides a Navigator, Directionality and MediaQuery); it brings its own
/// theme. Everything outside these screens is a callback.
class MacPoolRemoteHome extends StatefulWidget {
  const MacPoolRemoteHome({
    super.key,
    required this.session,
    required this.machines,
    required this.onConnect,
    required this.onUseOtherTool,
    required this.onToggleAcceleration,
    required this.onOpenPortal,
    required this.onOpenDownload,
    this.onBuyTraffic,
    this.onOpenNotifications,
    this.onOpenHelp,
    this.onOpenSettings,
    this.onNetworkSettings,
    this.language,
    this.brightness,
    this.fonts = const MacPoolFonts(),
    this.now,
    this.topInset = 36,
  });

  final SessionController session;
  final MachinesController machines;

  /// Connect to a machine whose view says [MachineStatus.canConnect].
  final void Function(Order order) onConnect;

  /// Show the "connect with other tools" details of a machine.
  final void Function(Order order) onUseOtherTool;

  /// The acceleration switch was flipped to [on]. The host confirms (the
  /// switch restarts RustDesk on the Mac) and then calls
  /// [MachinesController.setAcceleration].
  final void Function(Order order, bool on) onToggleAcceleration;

  /// Open the portal (rent a Mac, choose a plan).
  final VoidCallback onOpenPortal;

  /// Open the download page of a new version.
  final void Function(String url) onOpenDownload;

  /// Optional entries that belong to later screens. Null: shown but inert
  /// (buying traffic: disabled).
  final void Function(Order order)? onBuyTraffic;
  final VoidCallback? onOpenNotifications;
  final VoidCallback? onOpenHelp;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onNetworkSettings;

  /// The UI language. Null: a notifier is created from the platform's
  /// locale. The language pickers write to it.
  final ValueNotifier<MacPoolLanguage>? language;

  /// Null: follow the platform.
  final Brightness? brightness;
  final MacPoolFonts fonts;

  /// The clock for relative times. Null: [DateTime.now].
  final DateTime Function()? now;

  /// Room at the top for the window's own controls (the design's title
  /// bar).
  final double topInset;

  @override
  State<MacPoolRemoteHome> createState() => _MacPoolRemoteHomeState();
}

class _MacPoolRemoteHomeState extends State<MacPoolRemoteHome> {
  ValueNotifier<MacPoolLanguage>? _ownLanguage;

  ValueNotifier<MacPoolLanguage> get _language =>
      widget.language ??
      (_ownLanguage ??= ValueNotifier(MacPoolLanguage.fromLocale(
          WidgetsBinding.instance.platformDispatcher.locale)));

  @override
  void dispose() {
    _ownLanguage?.dispose();
    super.dispose();
  }

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  Widget build(BuildContext context) {
    final brightness =
        widget.brightness ?? MediaQuery.platformBrightnessOf(context);
    return ValueListenableBuilder<MacPoolLanguage>(
      valueListenable: _language,
      builder: (context, language, _) {
        final strings = MacPoolStrings(language);
        final theme = macPoolThemeData(brightness, fonts: widget.fonts);
        final tokens = theme.extension<MacPoolTokens>()!;
        return Theme(
          data: theme,
          child: MacPoolFontScope(
            fonts: widget.fonts,
            child: MacPoolStringsScope(
              strings: strings,
              child: Builder(
                builder: (context) => DefaultTextStyle(
                  style: context.mpText.callout,
                  child: ColoredBox(
                    color: tokens.page,
                    child: ListenableBuilder(
                      listenable: widget.session,
                      builder: (context, _) => _screen(context, language),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _setLanguage(MacPoolLanguage l) => _language.value = l;

  Widget _screen(BuildContext context, MacPoolLanguage language) {
    final session = widget.session;
    // An outdated version blocks everything, signed in or not.
    if (session.updateRequired) {
      return UpdateRequiredScreen(
        key: const ValueKey('macpool-update-required'),
        currentVersion: session.appVersion,
        latestVersion: session.config?.latestVersion,
        downloadUrl: session.downloadUrl,
        onOpenDownload: widget.onOpenDownload,
        topInset: widget.topInset,
      );
    }
    switch (session.status) {
      case SessionStatus.starting:
        return SplashScreen(
            key: const ValueKey('macpool-splash'), topInset: widget.topInset);
      case SessionStatus.signedOut:
        return SignInScreen(
          key: const ValueKey('macpool-sign-in'),
          session: session,
          language: language,
          onLanguageChanged: _setLanguage,
          now: _now,
          topInset: widget.topInset,
          onNetworkSettings: widget.onNetworkSettings,
        );
      case SessionStatus.signedIn:
        return AppShell(
          key: const ValueKey('macpool-shell'),
          session: session,
          language: language,
          onLanguageChanged: _setLanguage,
          onOpenDownload: widget.onOpenDownload,
          onOpenNotifications: widget.onOpenNotifications,
          onOpenHelp: widget.onOpenHelp,
          onOpenSettings: widget.onOpenSettings,
          topInset: widget.topInset,
          page: (context, notices) => _RelativeTimeTicker(
            builder: (context) => MachineListPage(
              machines: widget.machines,
              now: _now,
              notices: notices,
              onConnect: widget.onConnect,
              onUseOtherTool: widget.onUseOtherTool,
              onToggleAcceleration: widget.onToggleAcceleration,
              onOpenPortal: widget.onOpenPortal,
              onBuyTraffic: widget.onBuyTraffic,
            ),
          ),
        );
    }
  }
}

/// Rebuilds every 30 seconds so that "updated 2 minutes ago" stays right.
class _RelativeTimeTicker extends StatefulWidget {
  const _RelativeTimeTicker({required this.builder});

  final WidgetBuilder builder;

  @override
  State<_RelativeTimeTicker> createState() => _RelativeTimeTickerState();
}

class _RelativeTimeTickerState extends State<_RelativeTimeTicker> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
        const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
