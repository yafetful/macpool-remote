import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'acceleration.dart';
import 'device_code.dart';
import 'machine_detail.dart';
import 'machine_list.dart';
import 'notifications_page.dart';
import 'preferences.dart';
import 'session_outcome.dart';
import 'settings_page.dart';
import 'shell.dart';
import 'sign_in.dart';
import 'startup.dart';
import 'strings.dart';
import 'theme.dart';
import 'traffic_purchase.dart';

// The root of the MacPool UI: picks the splash, the "update required"
// screen, the sign-in screen or the signed-in shell from the session, moves
// between the pages of the shell, and shows what happened to a remote
// session that failed or ended over the machine's detail page.

/// The MacPool screens. Mount it below a [MaterialApp] (or any widget that
/// provides a Navigator, Directionality, MediaQuery and Material
/// localizations); it brings its own theme, language and appearance (from
/// [preferences]). It moves between the machine list, a machine's detail
/// page, buying traffic and waiting for the payment, the notifications and
/// the settings itself, confirms acceleration switches and opens portal
/// pages. When [outcomes] has an outcome to show, it opens the machine's
/// detail page and shows the outcome over it. What only the host can do is
/// a callback.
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
    this.outcomes,
    this.deviceCode,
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

  /// What happened to the remote sessions started from here. Null: nothing
  /// is shown.
  final SessionOutcomeController? outcomes;

  /// Connecting with a device code. Null: not offered.
  final DeviceCodeEntry? deviceCode;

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
      this.focus = 0,
      this.fresh = false,
      this.tab = SettingsTab.account});

  final _Page page;
  final String? orderId;

  /// Detail: scroll to "use another tool".
  final bool otherTools;

  /// Detail: a new value scrolls to "use another tool" again.
  final int focus;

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

  /// The serial of the last session outcome the page stack followed.
  int _outcomeSerial = 0;
  int _focusRequests = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.outcomes?.addListener(_onOutcome);
  }

  @override
  void didUpdateWidget(MacPoolRemoteHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.outcomes != widget.outcomes) {
      oldWidget.outcomes?.removeListener(_onOutcome);
      widget.outcomes?.addListener(_onOutcome);
    }
  }

  @override
  void dispose() {
    widget.outcomes?.removeListener(_onOutcome);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// A new session outcome: show the machine's detail page under it (the
  /// list stays below it, for "back").
  void _onOutcome() {
    final o = widget.outcomes?.current;
    if (!mounted) return;
    if (o == null || o.serial == _outcomeSerial) {
      setState(() {});
      return;
    }
    _outcomeSerial = o.serial;
    final id = o.orderId;
    setState(() {
      if (id == null) return;
      _ensureGeneration();
      final top = _stack.last;
      if (top.page == _Page.detail && top.orderId == id) return;
      _stack = [const _Route(_Page.list), _Route(_Page.detail, orderId: id)];
    });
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
  /// show on the card and the detail page. True when confirmed.
  Future<bool> _toggleAcceleration(
      BuildContext context, Order order, bool on) async {
    final machines = widget.machines;
    final entry = machines.entry(order.id);
    if (entry == null) return false;
    final confirmed = await showAccelerationDialog(
      context,
      order: entry.order,
      on: on,
      canBuy: canBuyTrafficFor(machines, entry),
    );
    if (!confirmed || !mounted) return false;
    unawaited(machines.setAcceleration(order.id, on));
    widget.onAccelerationConfirmed?.call(entry.order, on);
    return true;
  }

  /// "Connect with a device code": asks for the code, then connects.
  Future<void> _connectByCode(BuildContext context) async {
    final entry = widget.deviceCode;
    if (entry == null) return;
    final id = await showDeviceCodeDialog(context, entry);
    if (id == null || !mounted) return;
    entry.onConnect(id);
  }

  /// The session outcome over the page, with what its buttons do.
  Widget _outcomePanel(BuildContext context, SessionOutcome o) {
    final outcomes = widget.outcomes!;
    final machines = widget.machines;
    final id = o.orderId;
    final entry = id == null ? null : machines.entry(id);
    final canBuy =
        id != null && entry != null && widget.purchases.offerFor(id).canBuy;
    void closeAnd(void Function(Order order) then) {
      outcomes.dismiss();
      final e = id == null ? null : machines.entry(id);
      if (e != null) then(e.order);
    }

    return SessionOutcomePanel(
      key: ValueKey('macpool-outcome-panel-${o.serial}'),
      outcome: o,
      entry: entry,
      canBuy: canBuy,
      formatId: widget.deviceCode?.format,
      actions: SessionOutcomeActions(
        onClose: outcomes.dismiss,
        onRetry: () {
          if (id == null) {
            outcomes.dismiss();
            widget.deviceCode?.onConnect(o.peerId);
          } else {
            closeAnd(widget.onConnect);
          }
        },
        onBuy: () => closeAnd((order) => _openBuy(order)),
        onTurnOff: () async {
          final e = id == null ? null : machines.entry(id);
          if (e == null) return;
          if (await _toggleAcceleration(context, e.order, false)) {
            outcomes.dismiss();
          }
        },
        onUseUu: () => closeAnd((order) => setState(() {
              _ensureGeneration();
              _stack = [
                const _Route(_Page.list),
                _Route(_Page.detail,
                    orderId: order.id,
                    otherTools: true,
                    focus: ++_focusRequests),
              ];
            })),
        onContactSupport: () =>
            unawaited(widget.portalLinks.open(WebPaths.help)),
        onBackToList: () {
          outcomes.dismiss();
          _root(const _Route(_Page.list));
        },
      ),
    );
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
                      listenable: Listenable.merge([
                        widget.session,
                        widget.notifications,
                        widget.outcomes,
                      ]),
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
        final outcome = widget.outcomes?.current;
        final shell = AppShell(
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
        // Always a stack, so the shell keeps its state when an outcome
        // appears over it.
        return Stack(
          key: const ValueKey('macpool-shell-stack'),
          children: [
            Positioned.fill(child: shell),
            if (outcome != null)
              Positioned.fill(
                child: ListenableBuilder(
                  listenable:
                      Listenable.merge([widget.machines, widget.purchases]),
                  builder: (context, _) {
                    final o = widget.outcomes?.current;
                    return o == null
                        ? const SizedBox.shrink()
                        : _outcomePanel(context, o);
                  },
                ),
              ),
          ],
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
          onConnectByCode:
              widget.deviceCode == null ? null : () => _connectByCode(context),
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
          focusRequest: route.focus,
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
