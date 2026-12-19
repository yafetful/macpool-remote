import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'acceleration.dart';
import 'machine_detail.dart';
import 'machine_list.dart';
import 'notifications_page.dart';
import 'preferences.dart';
import 'settings_page.dart';
import 'shell.dart';
import 'sign_in.dart';
import 'startup.dart';
import 'strings.dart';
import 'theme.dart';
import 'traffic_purchase.dart';

// The root of the MacPool UI: picks the splash, the "update required"
// screen, the sign-in screen or the signed-in shell from the session, and
// moves between the pages of the shell.

/// The MacPool screens. Mount it below a [MaterialApp] (or any widget that
/// provides a Navigator, Directionality, MediaQuery and Material
/// localizations); it brings its own theme, language and appearance (from
/// [preferences]). It moves between the machine list, a machine's detail
/// page, buying traffic and waiting for the payment, the notifications and
/// the settings itself, confirms acceleration switches and opens portal
/// pages. What only the host can do is a callback.
class MacPoolRemoteHome extends StatefulWidget {
  const MacPoolRemoteHome({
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
    this.fonts = const MacPoolFonts(),
    this.now,
    this.topInset = 36,
  });

  final SessionController session;
  final MachinesController machines;
  final TrafficPurchaseController purchases;
  final NotificationsController notifications;

  /// Opens portal pages (renew, reinstall, notifications, billing, ...).
  final PortalLinks portalLinks;

  /// Language and appearance; the settings page changes them.
  final MacPoolPreferences preferences;

  /// The RustDesk version this build is based on (About).
  final String rustDeskVersion;

  /// Connect to a machine whose view says [MachineStatus.canConnect].
  final void Function(Order order) onConnect;

  /// Open the portal (rent a Mac, choose a plan).
  final VoidCallback onOpenPortal;

  /// Open an outside page in the browser: a new version of this app,
  /// another tool (UU Remote, official RustDesk), the source code.
  final void Function(String url) onOpenUrl;

  /// Optional: the customer confirmed switching acceleration of [order] to
  /// [on]; [MachinesController.setAcceleration] has been called.
  final void Function(Order order, bool on)? onAccelerationConfirmed;

  /// Help in the sidebar. Null: inert.
  final VoidCallback? onOpenHelp;

  /// The host's network and proxy settings. Null: shown as not available.
  final VoidCallback? onNetworkSettings;

  final MacPoolFonts fonts;

  /// The clock for relative times. Null: [DateTime.now].
  final DateTime Function()? now;

  /// Room at the top for the window's own controls (the design's title
  /// bar).
  final double topInset;

  @override
  State<MacPoolRemoteHome> createState() => _MacPoolRemoteHomeState();
}

enum _Page { list, detail, buy, notifications, settings }

/// One page of the shell; the pages form a stack per sidebar section.
@immutable
class _Route {
  const _Route(this.page,
      {this.orderId,
      this.otherTools = false,
      this.fresh = false,
      this.tab = SettingsTab.account});

  final _Page page;
  final String? orderId;

  /// Detail: scroll to "use another tool".
  final bool otherTools;

  /// Buy: without the offer to continue an unpaid payment.
  final bool fresh;
  final SettingsTab tab;

  String get key => switch (page) {
        _Page.list => 'list',
        _Page.detail => 'detail-$orderId',
        _Page.buy => 'buy-$orderId',
        _Page.notifications => 'notifications',
        _Page.settings => 'settings-${tab.name}',
      };
}

class _MacPoolRemoteHomeState extends State<MacPoolRemoteHome>
    with WidgetsBindingObserver {
  /// The pages, the root first, for the session generation they were
  /// opened in.
  List<_Route> _stack = const [_Route(_Page.list)];
  int _stackGeneration = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    // "Follow system" follows a change of the system's language.
    if (mounted) setState(() {});
  }

  void _push(_Route r) => setState(() {
        _ensureGeneration();
        _stack = [..._stack, r];
      });

  void _pop() => setState(() {
        _ensureGeneration();
        if (_stack.length > 1) {
          _stack = _stack.sublist(0, _stack.length - 1);
        }
      });

  void _root(_Route r) => setState(() {
        _stackGeneration = widget.session.generation;
        _stack = [r];
      });

  void _ensureGeneration() {
    if (_stackGeneration != widget.session.generation) {
      _stackGeneration = widget.session.generation;
      _stack = const [_Route(_Page.list)];
    }
  }

  /// The stack for the current session; a stack from before a sign-out is
  /// not shown again.
  List<_Route> get _current => _stackGeneration == widget.session.generation
      ? _stack
      : const [_Route(_Page.list)];

  void _openDetail(Order order, {bool otherTools = false}) =>
      _push(_Route(_Page.detail, orderId: order.id, otherTools: otherTools));

  void _openBuy(Order order, {bool fresh = false}) =>
      _push(_Route(_Page.buy, orderId: order.id, fresh: fresh));

  void _openSettings(SettingsTab tab) =>
      _root(_Route(_Page.settings, tab: tab));

  void _navigate(ShellSection section) => _root(switch (section) {
        ShellSection.machines => const _Route(_Page.list),
        ShellSection.notifications => const _Route(_Page.notifications),
        ShellSection.settings => const _Route(_Page.settings),
      });

  /// Confirms switching acceleration, then switches; progress and failures
  /// show on the card and the detail page.
  Future<void> _toggleAcceleration(
      BuildContext context, Order order, bool on) async {
    final machines = widget.machines;
    final entry = machines.entry(order.id);
    if (entry == null) return;
    final confirmed = await showAccelerationDialog(
      context,
      order: entry.order,
      on: on,
      canBuy: canBuyTrafficFor(machines, entry),
    );
    if (!confirmed || !mounted) return;
    unawaited(machines.setAcceleration(order.id, on));
    widget.onAccelerationConfirmed?.call(entry.order, on);
  }

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  Widget build(BuildContext context) {
    final platformBrightness = MediaQuery.platformBrightnessOf(context);
    return ListenableBuilder(
      listenable: widget.preferences,
      builder: (context, _) {
        final prefs = widget.preferences;
        final language = prefs.languageFor(
            WidgetsBinding.instance.platformDispatcher.locale);
        final brightness = prefs.brightnessFor(platformBrightness);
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
                      listenable: Listenable.merge(
                          [widget.session, widget.notifications]),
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

  void _setLanguage(MacPoolLanguage l) =>
      widget.preferences.setLanguage(LanguageChoice.of(l));

  Widget _screen(BuildContext context, MacPoolLanguage language) {
    final session = widget.session;
    // An outdated version blocks everything, signed in or not.
    if (session.updateRequired) {
      return UpdateRequiredScreen(
        key: const ValueKey('macpool-update-required'),
        currentVersion: session.appVersion,
        latestVersion: session.config?.latestVersion,
        downloadUrl: session.downloadUrl,
        onOpenDownload: widget.onOpenUrl,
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
        final stack = _current;
        final route = stack.last;
        final previous = stack.length > 1 ? stack[stack.length - 2] : null;
        final section = switch (stack.first.page) {
          _Page.notifications => ShellSection.notifications,
          _Page.settings => ShellSection.settings,
          _ => ShellSection.machines,
        };
        final unread = widget.notifications.unreadCount ??
            session.account?.unread ??
            0;
        return AppShell(
          key: const ValueKey('macpool-shell'),
          session: session,
          active: section,
          unread: unread,
          onNavigate: _navigate,
          onOpenSettings: _openSettings,
          onOpenDownload: widget.onOpenUrl,
          onOpenHelp: widget.onOpenHelp,
          topInset: widget.topInset,
          pageKey: ValueKey('macpool-page-${route.key}'),
          page: (context, notices) => _RelativeTimeTicker(
            builder: (context) =>
                _page(context, route, previous, notices),
          ),
        );
    }
  }

  /// The back button's text on a page opened from [previous].
  String? _backLabel(MacPoolStrings s, _Route? previous) =>
      switch (previous?.page) {
        _Page.notifications => s[S.navNotifications],
        _Page.list => s[S.myMachines],
        _ => null,
      };

  Widget _page(BuildContext context, _Route route, _Route? previous,
      List<Widget> notices) {
    final s = context.s;
    final session = widget.session;
    switch (route.page) {
      case _Page.list:
        return MachineListPage(
          machines: widget.machines,
          purchases: widget.purchases,
          now: _now,
          notices: notices,
          onConnect: widget.onConnect,
          onOpenDetails: _openDetail,
          onUseOtherTool: (o) => _openDetail(o, otherTools: true),
          onToggleAcceleration: (o, on) => _toggleAcceleration(context, o, on),
          onOpenPortal: widget.onOpenPortal,
          onBuyTraffic: _openBuy,
        );
      case _Page.detail:
        final id = route.orderId!;
        return MachineDetailPage(
          key: ValueKey('macpool-detail-$id'),
          orderId: id,
          machines: widget.machines,
          purchases: widget.purchases,
          links: widget.portalLinks,
          now: _now,
          notices: notices,
          focusOtherTools: route.otherTools,
          toolDownloads: session.toolDownloads,
          backLabel: previous?.page == _Page.notifications
              ? _backLabel(s, previous)
              : null,
          onBack: _pop,
          onConnect: widget.onConnect,
          onToggleAcceleration: (o, on) => _toggleAcceleration(context, o, on),
          onOpenDownload: widget.onOpenUrl,
          onBuyTraffic: _openBuy,
        );
      case _Page.buy:
        final id = route.orderId!;
        return TrafficPurchasePage(
          key: ValueKey('macpool-buy-$id'),
          orderId: id,
          machines: widget.machines,
          purchases: widget.purchases,
          links: widget.portalLinks,
          now: _now,
          notices: notices,
          fresh: route.fresh,
          backLabel: _backLabel(s, previous),
          onBack: _pop,
          onConnect: widget.onConnect,
        );
      case _Page.notifications:
        return NotificationsPage(
          key: const ValueKey('macpool-notifications-page'),
          notifications: widget.notifications,
          machines: widget.machines,
          links: widget.portalLinks,
          now: _now,
          notices: notices,
          onOpenMachine: _openDetail,
        );
      case _Page.settings:
        return SettingsPage(
          tab: route.tab,
          onTab: (tab) => setState(() {
            _ensureGeneration();
            _stack = [
              ..._stack.sublist(0, _stack.length - 1),
              _Route(_Page.settings, tab: tab),
            ];
          }),
          session: session,
          preferences: widget.preferences,
          links: widget.portalLinks,
          onOpenUrl: widget.onOpenUrl,
          rustDeskVersion: widget.rustDeskVersion,
          onNetworkSettings: widget.onNetworkSettings,
          // About says "update available" itself, with the download.
          notices: route.tab == SettingsTab.about
              ? [
                  for (final n in notices)
                    if (n.key != const ValueKey('macpool-update-available')) n
                ]
              : notices,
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
