import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import '../dialogs.dart';
import '../icons.dart';
import '../portal_failure.dart';
import '../preferences.dart';
import '../settings_page.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets.dart';
import 'mobile_frame.dart';

// The phone's "me" tab (design D6): the account at the top, the language
// and appearance, the host's network settings, help, about, and signing
// out. The parts open the settings page's parts as pages of their own
// (SettingsPage.embedded); everything that stays on the web opens there.

class MobileMePage extends StatefulWidget {
  const MobileMePage({
    super.key,
    required this.session,
    required this.preferences,
    required this.links,
    required this.onOpenPart,
    this.onNetworkSettings,
    this.onOpenHelp,
    this.notices = const [],
  });

  final SessionController session;
  final MacPoolPreferences preferences;
  final PortalLinks links;

  /// Opens a part of the settings as a page.
  final ValueChanged<SettingsTab> onOpenPart;

  /// The host's network and proxy settings. Null: shown as not available.
  final VoidCallback? onNetworkSettings;

  /// The host's help. Null: the portal's help page.
  final VoidCallback? onOpenHelp;
  final List<Widget> notices;

  @override
  State<MobileMePage> createState() => _MobileMePageState();
}

class _MobileMePageState extends State<MobileMePage> {
  late final _portal = PortalOpenTracker<int>(widget.links, () {
    if (mounted) setState(() {});
  });

  @override
  void dispose() {
    _portal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(
          [widget.session, widget.preferences, widget.links]),
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final session = widget.session;
    final prefs = widget.preferences;
    final account = session.account;
    final email = account?.email ?? session.email ?? '';
    final name = account?.displayName ?? email;
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    final network = widget.onNetworkSettings;
    final failure = _portal.noteFor(0);

    final appearance = switch (prefs.appearance) {
      AppearanceChoice.system => s[S.followSystem],
      AppearanceChoice.light => s[S.light],
      AppearanceChoice.dark => s[S.dark],
    };
    final language = s.isZh ? s[S.languageZh] : s[S.languageEn];

    final profile = MpPressable(
      key: const ValueKey('macpool-me-profile'),
      onTap: () => widget.onOpenPart(SettingsTab.account),
      semanticLabel: '${s[S.tabAccount]}: $name',
      builder: (context, hover, pressed) => ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: pressed ? t.muted : t.surface,
            borderRadius: BorderRadius.circular(MacPoolMetrics.radiusLg),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: t.muted, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Text(initial,
                    style: text.title3.copyWith(height: 1.2)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.headline),
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (account?.displayName != null)
                          Text(email, style: text.footnote),
                        if (account != null)
                          MpBadge(
                            label: account.emailVerified
                                ? s[S.verified]
                                : s[S.unverified],
                            tone: account.emailVerified
                                ? Tone.success
                                : Tone.warning,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              MacPoolIcon(MacPoolIcons.chevronRight,
                  size: 16, color: t.textTertiary),
            ],
          ),
        ),
      ),
    );

    final children = <Widget>[
      Semantics(header: true, child: Text(s[S.navMe], style: text.title1)),
      ...widget.notices,
      if (session.offline)
        MpNote(
          key: const ValueKey('macpool-offline'),
          tone: Tone.warning,
          icon: MacPoolIcons.cloudOff,
          child: Text('${s[S.offlineIndicator]}. ${s[S.offlineHint]}'),
        ),
      profile,
      MobileGroup(children: [
        MobileRow(
          key: const ValueKey('macpool-me-preferences'),
          icon: MacPoolIcons.sunMoon,
          title: s[S.tabPreferences],
          subtitle: '$language · $appearance',
          onTap: () => widget.onOpenPart(SettingsTab.preferences),
        ),
        MobileRow(
          key: const ValueKey('macpool-me-network'),
          icon: MacPoolIcons.network,
          title: s[S.tabNetwork],
          subtitle: network == null ? s[S.notAvailableYet] : s[S.networkHint],
          onTap: network,
        ),
      ]),
      MobileGroup(children: [
        MobileRow(
          key: const ValueKey('macpool-me-help'),
          icon: MacPoolIcons.circleHelp,
          title: s[S.helpCenter],
          external: true,
          semanticLabel: '${s[S.helpCenter]} (${s[S.opensInBrowser]})',
          onTap: widget.onOpenHelp ?? () => _portal.open(WebPaths.help, 0),
        ),
        MobileRow(
          key: const ValueKey('macpool-me-about'),
          icon: MacPoolIcons.info,
          title: s[S.tabAbout],
          subtitle: s.f(S.version, {'version': session.appVersion}),
          onTap: () => widget.onOpenPart(SettingsTab.about),
        ),
      ]),
      if (failure != null) failure,
      MpButton(
        key: const ValueKey('macpool-me-sign-out'),
        kind: ButtonKind.weak,
        size: ButtonSize.large,
        expand: true,
        icon: MacPoolIcons.logOut,
        label: session.signingOut ? s[S.signingOut] : s[S.signOut],
        busy: session.signingOut,
        onPressed: () async {
          if (await showSignOutDialog(context)) {
            await session.signOut();
          }
        },
      ),
    ];
    return Column(
      key: const ValueKey('macpool-me'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: 16),
          children[i],
        ],
      ],
    );
  }
}
