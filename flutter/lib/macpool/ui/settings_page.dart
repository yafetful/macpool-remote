import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'art.dart';
import 'dialogs.dart';
import 'icons.dart';
import 'layout.dart';
import 'licenses.dart';
import 'portal_failure.dart';
import 'preferences.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

// Account and settings (design C2) with About (C3), kept small: the account
// with the pages that stay on the web, language and appearance, the host's
// network settings, and the version, updates and licences. Everything but
// the account's web pages and the update check works offline.

/// The parts of the settings page.
enum SettingsTab { account, preferences, network, about }

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.tab,
    required this.onTab,
    required this.session,
    required this.preferences,
    required this.links,
    required this.onOpenUrl,
    required this.rustDeskVersion,
    this.onNetworkSettings,
    this.notices = const [],
    this.embedded = false,
  });

  /// Only the part [tab], without the page's title, its own navigation and
  /// the part's heading: a page of the phone's "Me" tab, whose head says
  /// which part it is.
  final bool embedded;

  final SettingsTab tab;
  final ValueChanged<SettingsTab> onTab;
  final SessionController session;
  final MacPoolPreferences preferences;
  final PortalLinks links;

  /// Opens an outside page (source code, downloads) in the browser.
  final ValueChanged<String> onOpenUrl;

  /// The RustDesk version this app is based on.
  final String rustDeskVersion;

  /// The host's network and proxy settings. Null: shown as not available.
  final VoidCallback? onNetworkSettings;
  final List<Widget> notices;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

enum _Check { idle, checking, latest, failed }

class _SettingsPageState extends State<SettingsPage> {
  var _check = _Check.idle;
  late final _portal = PortalOpenTracker<SettingsTab>(widget.links, () {
    if (mounted) setState(() {});
  });

  @override
  void dispose() {
    _portal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final text = context.mpText;
    if (widget.embedded) {
      return ListenableBuilder(
        listenable: Listenable.merge(
            [widget.session, widget.preferences, widget.links]),
        builder: (context, _) => KeyedSubtree(
          key: const ValueKey('macpool-settings'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final n in widget.notices) ...[n, const SizedBox(height: 16)],
              KeyedSubtree(
                key: ValueKey('macpool-settings-${widget.tab.name}'),
                child: _body(context),
              ),
            ],
          ),
        ),
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge(
          [widget.session, widget.preferences, widget.links]),
      builder: (context, _) => Column(
        key: const ValueKey('macpool-settings'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
              header: true,
              child: Text(s[S.settingsTitle], style: text.title1)),
          for (final n in widget.notices) ...[const SizedBox(height: 16), n],
          const SizedBox(height: 24),
          LayoutBuilder(builder: (context, c) {
            final body = ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: KeyedSubtree(
                key: ValueKey('macpool-settings-${widget.tab.name}'),
                child: _body(context),
              ),
            );
            if (c.maxWidth < 600) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(spacing: 4, runSpacing: 4, children: _nav(context)),
                  const SizedBox(height: 16),
                  body,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: c.maxWidth < 760 ? 128 : 148,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final n in _nav(context)) ...[
                        n,
                        const SizedBox(height: 4),
                      ],
                    ],
                  ),
                ),
                SizedBox(width: c.maxWidth < 760 ? 16 : 24),
                Expanded(
                    child: Align(alignment: Alignment.topLeft, child: body)),
              ],
            );
          }),
        ],
      ),
    );
  }

  List<Widget> _nav(BuildContext context) {
    final s = context.s;
    Widget item(SettingsTab tab, MacPoolIconData icon, S label) =>
        _SettingsNavItem(
          key: ValueKey('macpool-settings-tab-${tab.name}'),
          icon: icon,
          label: s[label],
          active: widget.tab == tab,
          onTap: () => widget.onTab(tab),
        );
    return [
      item(SettingsTab.account, MacPoolIcons.userRound, S.tabAccount),
      item(SettingsTab.preferences, MacPoolIcons.slidersHorizontal,
          S.tabPreferences),
      item(SettingsTab.network, MacPoolIcons.network, S.tabNetwork),
      item(SettingsTab.about, MacPoolIcons.info, S.tabAbout),
    ];
  }

  Widget _body(BuildContext context) {
    final children = switch (widget.tab) {
      SettingsTab.account => _account(context),
      SettingsTab.preferences => _preferences(context),
      SettingsTab.network => _network(context),
      SettingsTab.about => _about(context),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: 16),
          children[i],
        ],
      ],
    );
  }

  Widget _h2(BuildContext context, S key) => Semantics(
      header: true, child: Text(context.s[key], style: context.mpText.title3));

  /// The part's heading, unless [SettingsPage.embedded].
  List<Widget> _heading(BuildContext context, S key) =>
      widget.embedded ? const [] : [_h2(context, key)];

  // Account -----------------------------------------------------------------

  List<Widget> _account(BuildContext context) {
    final s = context.s;
    final session = widget.session;
    final account = session.account;
    final email = account?.email ?? session.email ?? '–';

    Widget portalLink(String key, String label, String path) => MpButton(
          key: ValueKey(key),
          kind: ButtonKind.text,
          label: label,
          semanticLabel: '$label (${s[S.opensInBrowser]})',
          trailingIcon: MacPoolIcons.arrowUpRight,
          busy: widget.links.pendingPath == path,
          onPressed: () => _portal.open(path, SettingsTab.account),
        );

    final failure = _portal.noteFor(SettingsTab.account);
    return [
      ..._heading(context, S.tabAccount),
      MpBlock(
        key: const ValueKey('macpool-settings-profile'),
        title: s[S.profile],
        children: [
          MpRows(children: [
            MpPrefRow(
              title: s[S.email],
              subtitle: email,
              trailing: account == null
                  ? null
                  : MpBadge(
                      label: account.emailVerified
                          ? s[S.verified]
                          : s[S.unverified],
                      tone: account.emailVerified
                          ? Tone.success
                          : Tone.warning),
            ),
            if (account?.displayName != null)
              MpPrefRow(title: s[S.name], subtitle: account!.displayName),
          ]),
        ],
      ),
      MpBlock(
        key: const ValueKey('macpool-settings-manage'),
        title: s[S.accountManage],
        trailing: Text(s[S.opsOpensIn], style: context.mpText.footnote),
        children: [
          MpRows(children: [
            MpPrefRow(
              title: s[S.billingRow],
              subtitle: s[S.billingHint],
              trailing: portalLink(
                  'macpool-settings-billing', s[S.viewBilling], WebPaths.billing),
            ),
            MpPrefRow(
              title: s[S.devicesRow],
              subtitle: s[S.devicesHint],
              trailing: portalLink(
                  'macpool-settings-devices', s[S.manage], WebPaths.devices),
            ),
          ]),
          if (failure != null) failure,
        ],
      ),
      Align(
        alignment: Alignment.centerRight,
        child: MpButton(
          key: const ValueKey('macpool-settings-sign-out'),
          kind: ButtonKind.weak,
          icon: MacPoolIcons.logOut,
          label: session.signingOut ? s[S.signingOut] : s[S.signOut],
          busy: session.signingOut,
          onPressed: () async {
            if (await showSignOutDialog(context)) {
              await session.signOut();
            }
          },
        ),
      ),
    ];
  }

  // Preferences -------------------------------------------------------------

  List<Widget> _preferences(BuildContext context) {
    final s = context.s;
    final text = context.mpText;
    final p = widget.preferences;
    return [
      ..._heading(context, S.tabPreferences),
      MpBlock(
        key: const ValueKey('macpool-settings-language'),
        title: s[S.language],
        children: [
          Text(s[S.displayLanguage], style: text.footnote),
          if (context.mpLayout.phone)
            _choices<LanguageChoice>(
              p.language,
              p.setLanguage,
              [
                MpSegment(LanguageChoice.system, s[S.followSystem],
                    key: const ValueKey('macpool-language-system')),
                MpSegment(LanguageChoice.zh, s[S.languageZh],
                    key: const ValueKey('macpool-language-zh')),
                MpSegment(LanguageChoice.en, s[S.languageEn],
                    key: const ValueKey('macpool-language-en')),
              ],
            )
          else
          Align(
            alignment: Alignment.centerLeft,
            child: MpSegmented<LanguageChoice>(
              semanticLabel: s[S.displayLanguage],
              segments: [
                MpSegment(LanguageChoice.system, s[S.followSystem],
                    key: const ValueKey('macpool-language-system')),
                MpSegment(LanguageChoice.zh, s[S.languageZh],
                    key: const ValueKey('macpool-language-zh')),
                MpSegment(LanguageChoice.en, s[S.languageEn],
                    key: const ValueKey('macpool-language-en')),
              ],
              value: p.language,
              onChanged: p.setLanguage,
            ),
          ),
          Text(s[S.languageHint], style: text.footnote),
        ],
      ),
      MpBlock(
        key: const ValueKey('macpool-settings-appearance'),
        title: s[S.appearance],
        children: [
          if (context.mpLayout.phone)
            _choices<AppearanceChoice>(
              p.appearance,
              p.setAppearance,
              [
                MpSegment(AppearanceChoice.system, s[S.followSystem],
                    key: const ValueKey('macpool-appearance-system')),
                MpSegment(AppearanceChoice.light, s[S.light],
                    key: const ValueKey('macpool-appearance-light')),
                MpSegment(AppearanceChoice.dark, s[S.dark],
                    key: const ValueKey('macpool-appearance-dark')),
              ],
            )
          else
          Align(
            alignment: Alignment.centerLeft,
            child: MpSegmented<AppearanceChoice>(
              semanticLabel: s[S.appearance],
              segments: [
                MpSegment(AppearanceChoice.system, s[S.followSystem],
                    icon: MacPoolIcons.sunMoon,
                    key: const ValueKey('macpool-appearance-system')),
                MpSegment(AppearanceChoice.light, s[S.light],
                    icon: MacPoolIcons.sun,
                    key: const ValueKey('macpool-appearance-light')),
                MpSegment(AppearanceChoice.dark, s[S.dark],
                    icon: MacPoolIcons.moon,
                    key: const ValueKey('macpool-appearance-dark')),
              ],
              value: p.appearance,
              onChanged: p.setAppearance,
            ),
          ),
          Text(s[S.appearanceHint], style: text.footnote),
        ],
      ),
    ];
  }

  /// A phone: the choices one under the other as radio rows, which keep
  /// their labels whole at any text size.
  Widget _choices<T>(
      T value, ValueChanged<T> onChanged, List<MpSegment<T>> options) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          MpOption(
            key: options[i].key,
            selected: options[i].value == value,
            label: options[i].label,
            onTap: () {
              if (options[i].value != value) onChanged(options[i].value);
            },
          ),
        ],
      ],
    );
  }

  // Network -----------------------------------------------------------------

  List<Widget> _network(BuildContext context) {
    final s = context.s;
    final open = widget.onNetworkSettings;
    return [
      ..._heading(context, S.tabNetwork),
      MpBlock(
        key: const ValueKey('macpool-settings-proxy'),
        title: s[S.proxyTitle],
        children: [
          MpPrefRow(
            title: s[S.networkRow],
            subtitle: open == null
                ? '${s[S.networkHint]} ${s[S.notAvailableYet]}'
                : s[S.networkHint],
            trailing: MpButton(
              key: const ValueKey('macpool-settings-open-network'),
              kind: ButtonKind.secondary,
              size: ButtonSize.small,
              icon: MacPoolIcons.network,
              label: s[S.openNetwork],
              tooltip: open == null ? s[S.notAvailableYet] : null,
              onPressed: open,
            ),
          ),
        ],
      ),
    ];
  }

  // About ---------------------------------------------------------------------

  Future<void> _checkUpdates() async {
    setState(() => _check = _Check.checking);
    await widget.session.refreshConfig();
    if (!mounted) return;
    setState(() {
      _check = widget.session.configError != null
          ? _Check.failed
          : widget.session.updateAvailable
              ? _Check.idle
              : _Check.latest;
    });
  }

  List<Widget> _about(BuildContext context) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final session = widget.session;
    final out = <Widget>[..._heading(context, S.tabAbout)];

    Widget dismiss(Color color) => MpIconButton(
          icon: MacPoolIcons.x,
          label: s[S.dismiss],
          size: 24,
          iconSize: 14,
          color: color,
          onPressed: () => setState(() => _check = _Check.idle),
        );

    final latest = session.config?.latestVersion;
    final download = session.downloadUrl;
    if (session.updateAvailable) {
      out.add(MpNote(
        key: const ValueKey('macpool-about-update'),
        tone: Tone.info,
        icon: MacPoolIcons.info,
        actions: [
          MpNoteAction(
            key: const ValueKey('macpool-about-download'),
            label: s[S.download],
            semanticLabel: '${s[S.download]} (${s[S.opensInBrowser]})',
            trailingIcon: MacPoolIcons.arrowUpRight,
            onPressed:
                download == null ? null : () => widget.onOpenUrl(download),
          ),
        ],
        child: Text(s.f(S.updateAvailable, {'version': latest ?? ''})),
      ));
    } else if (_check == _Check.latest) {
      out.add(MpNote(
        key: const ValueKey('macpool-about-latest'),
        tone: Tone.success,
        icon: MacPoolIcons.circleCheck,
        actions: [dismiss(t.success)],
        child: Text(s[S.upToDate]),
      ));
    }
    if (_check == _Check.failed) {
      out.add(MpNote(
        key: const ValueKey('macpool-about-check-failed'),
        tone: Tone.warning,
        icon: MacPoolIcons.triangleAlert,
        actions: [
          MpNoteAction(label: s[S.retryNow], onPressed: _checkUpdates),
        ],
        child: Text(s[S.updateCheckFailed]),
      ));
    }

    out.add(Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        key: const ValueKey('macpool-about-brand'),
        children: [
          const MacPoolMark(size: 56),
          const SizedBox(height: 8),
          Text(s[S.appName], style: text.title3),
          Text(s.f(S.version, {'version': session.appVersion}),
              key: const ValueKey('macpool-about-version'),
              style: text.footnote),
          const SizedBox(height: 8),
          MpButton(
            key: const ValueKey('macpool-about-check'),
            kind: ButtonKind.secondary,
            label: _check == _Check.checking
                ? s[S.checking]
                : s[S.checkUpdates],
            busy: _check == _Check.checking,
            onPressed: _checkUpdates,
          ),
        ],
      ),
    ));

    Widget page(String key, S label, String path) => MpButton(
          key: ValueKey(key),
          kind: ButtonKind.text,
          label: s[label],
          semanticLabel: '${s[label]} (${s[S.opensInBrowser]})',
          trailingIcon: MacPoolIcons.arrowUpRight,
          onPressed: () => _portal.open(path, SettingsTab.about),
        );
    final failure = _portal.noteFor(SettingsTab.about);
    out.add(MpBlock(
      key: const ValueKey('macpool-about-resources'),
      title: s[S.resources],
      children: [
        Wrap(
          spacing: 20,
          runSpacing: 4,
          children: [
            page('macpool-about-help', S.helpCenter, WebPaths.help),
            page('macpool-about-terms', S.terms, WebPaths.terms),
            page('macpool-about-privacy', S.privacy, WebPaths.privacy),
          ],
        ),
        if (failure != null) failure,
      ],
    ));

    Widget urlLink(String key, S label, String url, String copyLabel) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MpButton(
              key: ValueKey(key),
              kind: ButtonKind.text,
              strongText: true,
              icon: MacPoolIcons.codeXml,
              label: s[label],
              semanticLabel: '${s[label]} (${s[S.opensInBrowser]})',
              trailingIcon: MacPoolIcons.arrowUpRight,
              onPressed: () => widget.onOpenUrl(url),
            ),
            Row(
              children: [
                Flexible(
                  child: Text(url,
                      style: text.mono(MacPoolMetrics.textFootnote,
                          color: t.textSecondary)),
                ),
                const SizedBox(width: 4),
                MpCopyButton(read: () => url, label: copyLabel),
              ],
            ),
          ],
        );

    out.add(MpBlock(
      key: const ValueKey('macpool-about-open-source'),
      title: s[S.openSource],
      children: [
        Text(s[S.basedOn]),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MpFactRow(
                label: s[S.factBasedOn],
                value: 'RustDesk ${widget.rustDeskVersion}'),
            const SizedBox(height: 8),
            MpFactRow(label: s[S.factLicense], value: kLicense),
          ],
        ),
        const MpSeparator(),
        Text(s[S.sourceHint], style: text.footnote),
        urlLink('macpool-about-source', S.sourceCode, kSourceCodeUrl,
            s.f(S.copyItem, {'item': s[S.sourceCode]})),
        urlLink('macpool-about-upstream', S.rustdeskUpstream,
            kRustDeskUpstreamUrl,
            s.f(S.copyItem, {'item': s[S.rustdeskUpstream]})),
        const MpSeparator(),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s[S.thirdParty],
                style: text.callout
                    .copyWith(fontWeight: MacPoolMetrics.weightSemibold)),
            Text(s[S.thirdPartyHint],
                style: text.footnote.copyWith(color: t.textSecondary)),
            const SizedBox(height: 8),
            MpButton(
              key: const ValueKey('macpool-about-notices'),
              kind: ButtonKind.secondary,
              size: ButtonSize.small,
              label: s[S.viewNotices],
              onPressed: () => showNoticesDialog(
                  context, s[S.thirdParty], kThirdPartyNotices),
            ),
          ],
        ),
      ],
    ));
    return out;
  }
}

/// An entry of the settings' own navigation.
class _SettingsNavItem extends StatelessWidget {
  const _SettingsNavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final MacPoolIconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final text = context.mpText;
    return Semantics(
      selected: active,
      child: MpPressable(
        onTap: onTap,
        semanticLabel: label,
        builder: (context, hover, pressed) {
          final color = active ? t.accent : t.text;
          return Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: active ? t.accentSoft : (hover ? t.hover : null),
              borderRadius: BorderRadius.circular(MacPoolMetrics.radiusSm),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MacPoolIcon(icon, size: 18, color: color),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.callout.copyWith(
                          color: color,
                          height: 1.35,
                          fontWeight: active
                              ? MacPoolMetrics.weightSemibold
                              : MacPoolMetrics.weightNormal)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
