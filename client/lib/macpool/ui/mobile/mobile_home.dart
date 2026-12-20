import 'dart:async';

import 'package:flutter/material.dart' show Theme;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import '../acceleration.dart';
import '../app.dart' show RelativeTimeTicker;
import '../device_code.dart';
import '../layout.dart';
import '../machine_detail.dart';
import '../machine_list.dart';
import '../notifications_page.dart';
import '../preferences.dart';
import '../session_outcome.dart' show SessionOutcomeActions;
import '../settings_page.dart';
import '../shell.dart' show shellNotices;
import '../sign_in.dart';
import '../startup.dart';
import '../strings.dart';
import '../theme.dart';
import '../traffic_purchase.dart';
import 'mobile_detail.dart';
import 'mobile_frame.dart';
import 'mobile_me.dart';
import 'mobile_outcome.dart';

// The root of the phone layout (designs D1 to D7): the same screens and the
// same state as MacPoolRemoteHome, with a bottom navigation of three tabs
// (machines, notifications, me), a stack of pages per tab, the system back
// button, pull-to-refresh, and the safe areas of the screen. The pages are
// the desktop's pages laid out for a phone (MacPoolLayout.phoneLayout);
// "connect with a device code", the parts of the settings and the session
// outcome have phone pages and a sheet of their own.

/// The MacPool screens for a phone. Takes the same inputs as
/// [MacPoolRemoteHome]; mount it below a [MaterialApp] (or any widget that
/// provides a Navigator, Directionality, MediaQuery and Material
/// localizations). It brings its own theme, language and appearance.
///
/// The system back button closes what is open (a dialog, the session
/// outcome), then goes back a page, then returns to the machines tab. At the
/// root of the machines tab it calls [onBackAtRoot]; when that is null the
/// back is left to the enclosing route (the host decides, e.g. Android
/// leaves the app). A host with its own back handling can call
/// [MacPoolRemoteMobileHomeState.handleBack] through a [GlobalKey].
class MacPoolRemoteMobileHome extends StatefulWidget {
  const MacPoolRemoteMobileHome({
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
  });

  final SessionController session;
  final MachinesController machines;
  final TrafficPurchaseController purchases;
  final NotificationsController notifications;

  /// Opens portal pages (renew, reinstall, notifications, billing, ...).
  final PortalLinks portalLinks;

  /// Language and appearance; the "me" tab changes them.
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

  /// Help in the "me" tab. Null: the portal's help page.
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

  /// The system back button at the root of the machines tab, with nothing
  /// left to close. Null: the enclosing route may pop.
  final VoidCallback? onBackAtRoot;

  @override
  State<MacPoolRemoteMobileHome> createState() =>
      MacPoolRemoteMobileHomeState();
}

enum _Page { list, detail, buy, deviceCode, notifications, me, settings }

/// One page of a tab; the pages form a stack per tab.
@immutable
class _Route {
  const _Route(this.page,
      {this.orderId,
      this.otherTools = false,
      this.focus = 0,
      this.fresh = false,
      this.part = SettingsTab.account});

  final _Page page;
  final String? orderId;

  /// Detail: scroll to "use another tool"; a new [focus] scrolls again.
  final bool otherTools;
  final int focus;

  /// Buy: without the offer to continue an unpaid payment.
  final bool fresh;

  /// Settings: the part shown.
  final SettingsTab part;

  String get key => switch (page) {
        _Page.list => 'list',
        _Page.detail => 'detail-$orderId',
        _Page.buy => 'buy-$orderId',
        _Page.deviceCode => 'device-code',
        _Page.notifications => 'notifications',
        _Page.me => 'me',
        _Page.settings => 'settings-${part.name}',
      };
}

class MacPoolRemoteMobileHomeState extends State<MacPoolRemoteMobileHome>
    with WidgetsBindingObserver {
  static Map<MobileTab, List<_Route>> _roots() => {
        MobileTab.machines: const [_Route(_Page.list)],
        MobileTab.notifications: const [_Route(_Page.notifications)],
        MobileTab.me: const [_Route(_Page.me)],
      };

  /// The stacks of the tabs and the tab shown, for the session generation
  /// they were opened in.
  Map<MobileTab, List<_Route>> _stacks = _roots();
  MobileTab _tab = MobileTab.machines;
  int _stackGeneration = -1;
  PageStorageBucket _scrollPositions = PageStorageBucket();

  int _outcomeSerial = 0;
  int _focusRequests = 0;

  /// The version whose "update available" note was dismissed.
  String? _dismissedVersion;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.outcomes?.addListener(_onOutcome);
  }

  @override
  void didUpdateWidget(MacPoolRemoteMobileHome oldWidget) {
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

  @override
  void didChangeLocales(List<Locale>? locales) {
    // "Follow system" follows a change of the system's language.
    if (mounted) setState(() {});
  }

  // -------------------------------------------------------------------------
  // Navigation

  bool get _fresh => _stackGeneration == widget.session.generation;

  /// The tab shown; a stack from before a sign-out is not shown again.
  MobileTab get currentTab => _fresh ? _tab : MobileTab.machines;

  List<_Route> get _stack =>
      (_fresh ? _stacks : _roots())[currentTab] ?? const [];

  void _ensureGeneration() {
    if (!_fresh) {
      _stackGeneration = widget.session.generation;
      _stacks = _roots();
      _tab = MobileTab.machines;
      _scrollPositions = PageStorageBucket();
    }
  }

  void _setStack(MobileTab tab, List<_Route> stack) =>
      _stacks = {..._stacks, tab: stack};

  void _push(_Route r) => setState(() {
        _ensureGeneration();
        _setStack(_tab, [..._stacks[_tab]!, r]);
      });

  void _pop() => setState(() {
        _ensureGeneration();
        final stack = _stacks[_tab]!;
        if (stack.length > 1) _setStack(_tab, stack.sublist(0, stack.length - 1));
      });

  void _replaceTop(_Route r) => setState(() {
        _ensureGeneration();
        final stack = _stacks[_tab]!;
        _setStack(_tab, [...stack.sublist(0, stack.length - 1), r]);
      });

  /// A tab of the bottom navigation: the tab as it was left; the tab shown
  /// goes back to its first page.
  void _select(MobileTab tab) => setState(() {
        _ensureGeneration();
        if (_tab == tab) {
          _setStack(tab, _roots()[tab]!);
        } else {
          _tab = tab;
        }
      });

  void _openDetail(Order order, {bool otherTools = false}) =>
      _push(_Route(_Page.detail, orderId: order.id, otherTools: otherTools));

  void _openBuy(Order order, {bool fresh = false}) =>
      _push(_Route(_Page.buy, orderId: order.id, fresh: fresh));

  /// The machines tab with [order]'s detail page on top of the list.
  void _showMachine(String orderId,
          {bool otherTools = false, int focus = 0}) =>
      setState(() {
        _ensureGeneration();
        _tab = MobileTab.machines;
        _setStack(MobileTab.machines, [
          const _Route(_Page.list),
          _Route(_Page.detail,
              orderId: orderId, otherTools: otherTools, focus: focus),
        ]);
      });

  /// Whether the system back button has something to do here.
  bool get canHandleBack {
    final session = widget.session;
    if (session.updateRequired) return false;
    switch (session.status) {
      case SessionStatus.starting:
        return false;
      case SessionStatus.signedOut:
        return session.signIn?.phase == SignInPhase.waiting;
      case SessionStatus.signedIn:
        return widget.outcomes?.current != null ||
            _stack.length > 1 ||
            currentTab != MobileTab.machines;
    }
  }

  /// The system back button: closes the session outcome, goes back a page,
  /// or returns to the machines tab; on the sign-in screen, cancels the
  /// sign-in under way. False when there was nothing to do (the root of the
  /// machines tab).
  bool handleBack() {
    if (!canHandleBack) return false;
    final session = widget.session;
    if (session.status == SessionStatus.signedOut) {
      session.cancelSignIn();
      return true;
    }
    final outcomes = widget.outcomes;
    if (outcomes?.current != null) {
      outcomes!.dismiss();
      return true;
    }
    if (_stack.length > 1) {
      _pop();
    } else {
      setState(() {
        _ensureGeneration();
        _tab = MobileTab.machines;
      });
    }
    return true;
  }

  /// A new session outcome: show the machine's detail page under it.
  void _onOutcome() {
    final o = widget.outcomes?.current;
    if (!mounted) return;
    if (o == null || o.serial == _outcomeSerial) {
      setState(() {});
      return;
    }
    _outcomeSerial = o.serial;
    final id = o.orderId;
    if (id == null) {
      setState(() {});
      return;
    }
    final top = _stack.isEmpty ? null : _stack.last;
    if (currentTab == MobileTab.machines &&
        top?.page == _Page.detail &&
        top?.orderId == id) {
      setState(() {});
      return;
    }
    _showMachine(id);
  }

  // -------------------------------------------------------------------------
  // Actions

  Future<bool> _toggleAcceleration(
          BuildContext context, Order order, bool on) =>
      confirmAndSwitchAcceleration(
        context,
        machines: widget.machines,
        order: order,
        on: on,
        onConfirmed: widget.onAccelerationConfirmed,
        mounted: () => mounted,
      );

  SessionOutcomeActions _outcomeActions(
      BuildContext context, SessionOutcome o) {
    final outcomes = widget.outcomes!;
    final machines = widget.machines;
    final id = o.orderId;
    void closeAnd(void Function(Order order) then) {
      outcomes.dismiss();
      final e = id == null ? null : machines.entry(id);
      if (e != null) then(e.order);
    }

    return SessionOutcomeActions(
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
      onUseUu: () => closeAnd((order) => _showMachine(order.id,
          otherTools: true, focus: ++_focusRequests)),
      onContactSupport: () =>
          unawaited(widget.portalLinks.open(WebPaths.help)),
      onBackToList: () {
        outcomes.dismiss();
        setState(() {
          _ensureGeneration();
          _tab = MobileTab.machines;
          _setStack(MobileTab.machines, _roots()[MobileTab.machines]!);
        });
      },
    );
  }

  DateTime _now() => (widget.now ?? DateTime.now)();

  // -------------------------------------------------------------------------
  // Build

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
        final theme = macPoolThemeData(brightness, fonts: widget.fonts);
        final tokens = theme.extension<MacPoolTokens>()!;
        final dark = brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          // Status bar and navigation bar icons that read on the page.
          value: (dark
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark)
              .copyWith(
            statusBarColor: const Color(0x00000000),
            systemNavigationBarColor: tokens.page,
            systemNavigationBarIconBrightness:
                dark ? Brightness.light : Brightness.dark,
          ),
          child: Theme(
            data: theme,
            child: MacPoolFontScope(
              fonts: widget.fonts,
              child: MacPoolStringsScope(
                strings: MacPoolStrings(language),
                child: MacPoolLayoutScope(
                  layout: MacPoolLayout.phoneLayout,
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
                          builder: (context, _) => PopScope(
                            canPop:
                                !canHandleBack && widget.onBackAtRoot == null,
                            onPopInvokedWithResult: (didPop, _) {
                              if (didPop) return;
                              if (!handleBack()) widget.onBackAtRoot?.call();
                            },
                            child: _screen(context, language),
                          ),
                        ),
                      ),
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

  /// A screen before the shell (splash, update, sign-in), clear of the
  /// screen's edges.
  Widget _outside(BuildContext context, Widget child) {
    final safe = MediaQuery.paddingOf(context);
    return Padding(
      padding: EdgeInsets.only(
          left: safe.left, right: safe.right, bottom: safe.bottom),
      child: child,
    );
  }

  Widget _screen(BuildContext context, MacPoolLanguage language) {
    final session = widget.session;
    final top = MediaQuery.paddingOf(context).top;
    if (session.updateRequired) {
      return _outside(
        context,
        UpdateRequiredScreen(
          key: const ValueKey('macpool-update-required'),
          currentVersion: session.appVersion,
          latestVersion: session.config?.latestVersion,
          downloadUrl: session.downloadUrl,
          onOpenDownload: widget.onOpenUrl,
          topInset: top,
        ),
      );
    }
    switch (session.status) {
      case SessionStatus.starting:
        return _outside(context,
            SplashScreen(key: const ValueKey('macpool-splash'), topInset: top));
      case SessionStatus.signedOut:
        return _outside(
          context,
          SignInScreen(
            key: const ValueKey('macpool-sign-in'),
            session: session,
            language: language,
            onLanguageChanged: _setLanguage,
            now: _now,
            topInset: top,
            onNetworkSettings: widget.onNetworkSettings,
          ),
        );
      case SessionStatus.signedIn:
        return _shell(context);
    }
  }

  Widget _shell(BuildContext context) {
    final session = widget.session;
    final tab = currentTab;
    final stack = _stack;
    final route = stack.last;
    final previous = stack.length > 1 ? stack[stack.length - 2] : null;
    final unread =
        widget.notifications.unreadCount ?? session.account?.unread ?? 0;
    final outcome = widget.outcomes?.current;
    // The bottom navigation on the tabs' first pages and on the pages of
    // "me" and the device code (design D2, D6); the machine's pages have
    // their own bar or flow (D3, D4).
    final withNav = stack.length == 1 ||
        route.page == _Page.settings ||
        route.page == _Page.deviceCode;
    final notices = shellNotices(
      context,
      session: session,
      dismissedVersion: _dismissedVersion,
      onDismissUpdate: (v) => setState(() => _dismissedVersion = v),
      onOpenDownload: widget.onOpenUrl,
    );
    final page = _page(context, route, previous, notices);
    final frame = MobilePageFrame(
      key: const ValueKey('macpool-mobile-frame'),
      scrollKey: PageStorageKey('macpool-page-${tab.name}-${route.key}'),
      onRefresh: page.refresh,
      actionBar: page.actionBar,
      bottomNav: withNav
          ? MobileBottomNav(active: tab, unread: unread, onSelect: _select)
          : null,
      child: KeyedSubtree(
        key: ValueKey('macpool-page-${route.key}'),
        child: RelativeTimeTicker(builder: (context) => page.child),
      ),
    );
    // Always a stack, so the page keeps its state when an outcome appears
    // over it.
    return PageStorage(
      bucket: _scrollPositions,
      child: Stack(
        key: const ValueKey('macpool-shell-stack'),
        children: [
          Positioned.fill(child: frame),
          if (outcome != null)
            Positioned.fill(
              child: ListenableBuilder(
                listenable:
                    Listenable.merge([widget.machines, widget.purchases]),
                builder: (context, _) {
                  final o = widget.outcomes?.current;
                  if (o == null) return const SizedBox.shrink();
                  final id = o.orderId;
                  final entry = id == null ? null : widget.machines.entry(id);
                  return SessionOutcomeSheet(
                    outcome: o,
                    entry: entry,
                    canBuy: id != null &&
                        entry != null &&
                        widget.purchases.offerFor(id).canBuy,
                    formatId: widget.deviceCode?.format,
                    actions: _outcomeActions(context, o),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  /// The back button's text on a page opened from [previous].
  String? _backLabel(MacPoolStrings s, _Route? previous) =>
      switch (previous?.page) {
        _Page.notifications => s[S.navNotifications],
        _Page.list => s[S.myMachines],
        _ => null,
      };

  _PageParts _page(BuildContext context, _Route route, _Route? previous,
      List<Widget> notices) {
    final s = context.s;
    final session = widget.session;
    final machines = widget.machines;
    switch (route.page) {
      case _Page.list:
        return _PageParts(
          MachineListPage(
            machines: machines,
            purchases: widget.purchases,
            now: _now,
            notices: notices,
            onConnect: widget.onConnect,
            onOpenDetails: _openDetail,
            onUseOtherTool: (o) => _openDetail(o, otherTools: true),
            onToggleAcceleration: (o, on) =>
                _toggleAcceleration(context, o, on),
            onOpenPortal: widget.onOpenPortal,
            onBuyTraffic: _openBuy,
            onConnectByCode: widget.deviceCode == null
                ? null
                : () => _push(const _Route(_Page.deviceCode)),
          ),
          refresh: machines.refresh,
        );
      case _Page.detail:
        final id = route.orderId!;
        return _PageParts(
          MachineDetailPage(
            key: ValueKey('macpool-detail-$id'),
            orderId: id,
            machines: machines,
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
            showConnect: false,
            onBack: _pop,
            onConnect: widget.onConnect,
            onToggleAcceleration: (o, on) =>
                _toggleAcceleration(context, o, on),
            onOpenDownload: widget.onOpenUrl,
            onBuyTraffic: _openBuy,
          ),
          refresh: machines.refresh,
          actionBar: MobileMachineActionBar(
            orderId: id,
            machines: machines,
            purchases: widget.purchases,
            onConnect: widget.onConnect,
            onBuy: (o) => _openBuy(o),
            onOtherTools: () => _replaceTop(_Route(_Page.detail,
                orderId: id, otherTools: true, focus: ++_focusRequests)),
          ),
        );
      case _Page.buy:
        final id = route.orderId!;
        return _PageParts(
          TrafficPurchasePage(
            key: ValueKey('macpool-buy-$id'),
            orderId: id,
            machines: machines,
            purchases: widget.purchases,
            links: widget.portalLinks,
            now: _now,
            notices: notices,
            fresh: route.fresh,
            backLabel: _backLabel(s, previous),
            onBack: _pop,
            onConnect: widget.onConnect,
          ),
          refresh: machines.refresh,
        );
      case _Page.deviceCode:
        final entry = widget.deviceCode;
        return _PageParts(Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MobilePageHead(
              title: s[S.codeTitle],
              backLabel: s[S.myMachines],
              onBack: _pop,
            ),
            const SizedBox(height: 16),
            if (entry != null)
              DeviceCodeDialog(
                entry: entry,
                asPage: true,
                onResult: (id) {
                  _pop();
                  if (id != null) entry.onConnect(id);
                },
              ),
          ],
        ));
      case _Page.notifications:
        return _PageParts(
          NotificationsPage(
            key: const ValueKey('macpool-notifications-page'),
            notifications: widget.notifications,
            machines: machines,
            links: widget.portalLinks,
            now: _now,
            notices: notices,
            onOpenMachine: _openDetail,
          ),
          refresh: widget.notifications.load,
        );
      case _Page.me:
        return _PageParts(MobileMePage(
          session: session,
          preferences: widget.preferences,
          links: widget.portalLinks,
          notices: notices,
          onOpenPart: (part) => _push(_Route(_Page.settings, part: part)),
          onNetworkSettings: widget.onNetworkSettings,
          onOpenHelp: widget.onOpenHelp,
        ));
      case _Page.settings:
        final title = switch (route.part) {
          SettingsTab.account => s[S.tabAccount],
          SettingsTab.preferences => s[S.tabPreferences],
          SettingsTab.network => s[S.tabNetwork],
          SettingsTab.about => s[S.tabAbout],
        };
        return _PageParts(Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MobilePageHead(
                title: title, backLabel: s[S.navMe], onBack: _pop),
            const SizedBox(height: 16),
            SettingsPage(
              tab: route.part,
              onTab: (part) => _replaceTop(_Route(_Page.settings, part: part)),
              session: session,
              preferences: widget.preferences,
              links: widget.portalLinks,
              onOpenUrl: widget.onOpenUrl,
              rustDeskVersion: widget.rustDeskVersion,
              onNetworkSettings: widget.onNetworkSettings,
              embedded: true,
              // About says "update available" itself, with the download.
              notices: route.part == SettingsTab.about
                  ? [
                      for (final n in notices)
                        if (n.key != const ValueKey('macpool-update-available'))
                          n
                    ]
                  : notices,
            ),
          ],
        ));
    }
  }
}

/// A page with what its frame needs.
class _PageParts {
  const _PageParts(this.child, {this.refresh, this.actionBar});

  final Widget child;
  final Future<void> Function()? refresh;
  final Widget? actionBar;
}
