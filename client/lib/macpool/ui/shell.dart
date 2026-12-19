import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'art.dart';
import 'icons.dart';
import 'menus.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

// The signed-in window (design B1): sidebar with navigation and the account,
// and the page. The sidebar collapses to icons in narrow windows.

/// Builds the page; [notices] go under its head.
typedef ShellPageBuilder = Widget Function(
    BuildContext context, List<Widget> notices);

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.session,
    required this.language,
    required this.onLanguageChanged,
    required this.onOpenDownload,
    required this.page,
    this.onOpenNotifications,
    this.onOpenHelp,
    this.onOpenSettings,
    this.topInset = 0,
    this.pageKey,
  });

  final SessionController session;
  final MacPoolLanguage language;
  final ValueChanged<MacPoolLanguage> onLanguageChanged;
  final ValueChanged<String> onOpenDownload;
  final ShellPageBuilder page;

  /// Not part of this screen yet: null leaves the entry inert.
  final VoidCallback? onOpenNotifications;
  final VoidCallback? onOpenHelp;
  final VoidCallback? onOpenSettings;

  /// Room left at the top for the window's own controls.
  final double topInset;

  /// Identifies the page: a new key starts it scrolled to the top.
  final Key? pageKey;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  /// The version whose "update available" note was dismissed.
  String? _dismissedVersion;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    return ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) => LayoutBuilder(
        builder: (context, c) {
          final collapsed = c.maxWidth < MacPoolMetrics.collapseRailBelow;
          final gutter = collapsed ? 20.0 : 28.0;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Rail(
                session: widget.session,
                collapsed: collapsed,
                topInset: widget.topInset,
                language: widget.language,
                onLanguageChanged: widget.onLanguageChanged,
                onOpenNotifications: widget.onOpenNotifications,
                onOpenHelp: widget.onOpenHelp,
                onOpenSettings: widget.onOpenSettings,
              ),
              Expanded(
                child: ColoredBox(
                  color: t.page,
                  child: Padding(
                    padding: EdgeInsets.only(top: widget.topInset),
                    child: SingleChildScrollView(
                      key: widget.pageKey,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1140),
                          child: Padding(
                            padding:
                                EdgeInsets.fromLTRB(gutter, 12, gutter, 28),
                            child: widget.page(context, _notices(context)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _notices(BuildContext context) {
    final s = context.s;
    final session = widget.session;
    final notices = <Widget>[];
    final account = session.account;
    if (account?.suspended != null) {
      notices.add(MpNote(
        tone: Tone.danger,
        icon: MacPoolIcons.circleAlert,
        child: Text(s[S.accountSuspended]),
      ));
    }
    if (session.tokenNotSaved) {
      notices.add(MpNote(
        tone: Tone.warning,
        icon: MacPoolIcons.triangleAlert,
        child: Text(s[S.tokenNotSaved]),
      ));
    }
    final latest = session.config?.latestVersion;
    final url = session.downloadUrl;
    if (session.updateAvailable && latest != _dismissedVersion) {
      notices.add(KeyedSubtree(
        key: const ValueKey('macpool-update-available'),
        child: MpNote(
          tone: Tone.info,
          icon: MacPoolIcons.info,
          actions: [
            MpNoteAction(
              label: s[S.download],
              semanticLabel: '${s[S.download]} (${s[S.opensInBrowser]})',
              trailingIcon: MacPoolIcons.arrowUpRight,
              onPressed: url == null ? null : () => widget.onOpenDownload(url),
            ),
            MpIconButton(
              icon: MacPoolIcons.x,
              label: s[S.dismiss],
              size: 24,
              color: DefaultTextStyle.of(context).style.color,
              onPressed: () => setState(() => _dismissedVersion = latest),
            ),
          ],
          child: Text(s.f(S.updateAvailable, {'version': latest ?? ''})),
        ),
      ));
    }
    return notices;
  }
}

class _Rail extends StatelessWidget {
  const _Rail({
    required this.session,
    required this.collapsed,
    required this.topInset,
    required this.language,
    required this.onLanguageChanged,
    required this.onOpenNotifications,
    required this.onOpenHelp,
    required this.onOpenSettings,
  });

  final SessionController session;
  final bool collapsed;
  final double topInset;
  final MacPoolLanguage language;
  final ValueChanged<MacPoolLanguage> onLanguageChanged;
  final VoidCallback? onOpenNotifications;
  final VoidCallback? onOpenHelp;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final s = context.s;
    final width = collapsed
        ? MacPoolMetrics.railCollapsedWidth
        : MacPoolMetrics.railWidth;
    final hPad = collapsed ? 8.0 : 12.0;
    final unread = session.account?.unread ?? 0;
    return Container(
      key: const ValueKey('macpool-rail'),
      width: width,
      padding: EdgeInsets.fromLTRB(hPad, 12 + topInset, hPad, 16),
      decoration: BoxDecoration(
        color: t.rail,
        border: Border(right: BorderSide(color: t.separator)),
      ),
      child: Column(
        crossAxisAlignment:
            collapsed ? CrossAxisAlignment.center : CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.only(left: collapsed ? 0 : 4),
            child: Align(
              alignment: collapsed ? Alignment.center : Alignment.centerLeft,
              child: collapsed
                  ? const MacPoolMark(size: 32)
                  : MacPoolLogo(width: width - 2 * hPad - 4),
            ),
          ),
          const SizedBox(height: 20),
          _NavItem(
            icon: MacPoolIcons.monitor,
            label: s[S.navMachines],
            active: true,
            collapsed: collapsed,
            onTap: () {},
          ),
          const SizedBox(height: 4),
          _NavItem(
            icon: MacPoolIcons.bell,
            label: s[S.navNotifications],
            collapsed: collapsed,
            counter: unread,
            onTap: onOpenNotifications,
          ),
          const Spacer(),
          _NavItem(
            icon: MacPoolIcons.circleHelp,
            label: s[S.navHelp],
            collapsed: collapsed,
            trailing: MacPoolIcons.arrowUpRight,
            onTap: onOpenHelp,
          ),
          const SizedBox(height: 4),
          _NavItem(
            icon: MacPoolIcons.settings,
            label: s[S.navSettings],
            collapsed: collapsed,
            onTap: onOpenSettings,
          ),
          if (session.offline) ...[
            const SizedBox(height: 12),
            _OfflineIndicator(collapsed: collapsed),
          ],
          const SizedBox(height: 20),
          _Account(
            session: session,
            collapsed: collapsed,
            language: language,
            onLanguageChanged: onLanguageChanged,
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.collapsed,
    required this.onTap,
    this.active = false,
    this.counter = 0,
    this.trailing,
  });

  final MacPoolIconData icon;
  final String label;
  final bool collapsed;
  final bool active;
  final int counter;
  final MacPoolIconData? trailing;

  /// Null: inert (the page is not part of this screen yet).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final text = context.mpText;
    final count = counter > 99 ? '99+' : '$counter';
    Widget counterBadge() => Container(
          constraints: const BoxConstraints(minWidth: 20),
          height: 20,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: t.accentFill,
            borderRadius: BorderRadius.circular(MacPoolMetrics.radiusFull),
          ),
          alignment: Alignment.center,
          child: Text(count,
              style: text.caption.copyWith(color: t.onAccent, height: 1.35)),
        );
    return MpPressable(
      onTap: onTap,
      semanticLabel: label,
      builder: (context, hover, pressed) {
        final color = active ? t.accent : t.text;
        final style = (collapsed ? text.caption : text.callout).copyWith(
          color: color,
          height: 1.35,
          fontWeight: active
              ? MacPoolMetrics.weightSemibold
              : MacPoolMetrics.weightNormal,
        );
        final bg = active ? t.accentSoft : (hover ? t.hover : null);
        if (collapsed) {
          return Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(MacPoolMetrics.radiusSm),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: MacPoolIcon(icon, size: 20, color: color)),
                    const SizedBox(height: 4),
                    Text(label,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style),
                  ],
                ),
                if (counter > 0)
                  Positioned(right: 0, top: -8, child: counterBadge()),
              ],
            ),
          );
        }
        return Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(MacPoolMetrics.radiusSm),
          ),
          child: Row(
            children: [
              MacPoolIcon(icon, size: 20, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Text(label,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
              ),
              if (counter > 0) counterBadge(),
              if (trailing != null)
                MacPoolIcon(trailing!, size: 16, color: t.textSecondary),
            ],
          ),
        );
      },
    );
  }
}

class _OfflineIndicator extends StatelessWidget {
  const _OfflineIndicator({required this.collapsed});

  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final s = context.s;
    final text = context.mpText;
    final icon = MacPoolIcon(MacPoolIcons.cloudOff, size: 16, color: t.warning);
    return Semantics(
      key: const ValueKey('macpool-offline'),
      label: '${s[S.offlineIndicator]}. ${s[S.offlineHint]}',
      excludeSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(
            horizontal: collapsed ? 8 : 12, vertical: 8),
        decoration: BoxDecoration(
          color: t.warningSoft,
          borderRadius: BorderRadius.circular(MacPoolMetrics.radiusSm),
        ),
        child: collapsed
            ? icon
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(padding: const EdgeInsets.only(top: 2), child: icon),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s[S.offlineIndicator],
                            style: text.caption.copyWith(
                                color: t.warning,
                                fontWeight: MacPoolMetrics.weightSemibold)),
                        Text(s[S.offlineHint],
                            style: text.caption.copyWith(color: t.warning)),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

enum _AccountAction { zh, en, signOut }

class _Account extends StatelessWidget {
  const _Account({
    required this.session,
    required this.collapsed,
    required this.language,
    required this.onLanguageChanged,
  });

  final SessionController session;
  final bool collapsed;
  final MacPoolLanguage language;
  final ValueChanged<MacPoolLanguage> onLanguageChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final s = context.s;
    final text = context.mpText;
    final account = session.account;
    final email = account?.email ?? session.email ?? '';
    final name = account?.displayName ?? email;
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    final avatar = Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(color: t.muted, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Text(initial,
          style: text.body.copyWith(
              height: 1.35, fontWeight: MacPoolMetrics.weightSemibold)),
    );
    return Container(
      padding: EdgeInsets.fromLTRB(collapsed ? 0 : 4, 16, collapsed ? 0 : 4, 4),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.separator)),
      ),
      child: Builder(
        builder: (anchor) => MpPressable(
          key: const ValueKey('macpool-account'),
          semanticLabel: '${s[S.accountMenu]}: $name',
          onTap: () async {
            final chosen = await showMpMenu<_AccountAction>(
              anchor,
              [
                MpMenuItem(_AccountAction.zh, s[S.languageZh],
                    icon: MacPoolIcons.languages,
                    checked: language == MacPoolLanguage.zh),
                MpMenuItem(_AccountAction.en, s[S.languageEn],
                    icon: MacPoolIcons.languages,
                    checked: language == MacPoolLanguage.en),
                MpMenuItem(
                  _AccountAction.signOut,
                  session.signingOut ? s[S.signingOut] : s[S.signOut],
                  icon: MacPoolIcons.logOut,
                  enabled: !session.signingOut,
                ),
              ],
              above: true,
            );
            switch (chosen) {
              case _AccountAction.zh:
                onLanguageChanged(MacPoolLanguage.zh);
              case _AccountAction.en:
                onLanguageChanged(MacPoolLanguage.en);
              case _AccountAction.signOut:
                await session.signOut();
              case null:
                break;
            }
          },
          builder: (context, hover, pressed) => collapsed
              ? Center(child: avatar)
              : Row(
                  children: [
                    avatar,
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.callout.copyWith(
                                  height: 1.35,
                                  fontWeight: MacPoolMetrics.weightSemibold)),
                          if (account?.displayName != null)
                            Text(email,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.caption),
                        ],
                      ),
                    ),
                    MacPoolIcon(MacPoolIcons.chevronsUpDown,
                        size: 16, color: t.textSecondary),
                  ],
                ),
        ),
      ),
    );
  }
}
