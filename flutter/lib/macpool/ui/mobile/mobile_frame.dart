import 'package:flutter/material.dart' show RefreshIndicator;
import 'package:flutter/widgets.dart';

import '../icons.dart';
import '../layout.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets.dart';

// The phone's frame around a page (design D2 to D6): the status bar strip,
// the page scrolling with pull-to-refresh, an optional action bar and the
// bottom navigation, clear of the status bar, display cut-outs, the gesture
// bar and the keyboard.

/// The phone's tabs (design D2, D5, D6).
enum MobileTab { machines, notifications, me }

/// One screen of the phone: [child] scrolls between the status bar and
/// [actionBar] / [bottomNav]. [onRefresh]: pull-to-refresh calls it.
class MobilePageFrame extends StatelessWidget {
  const MobilePageFrame({
    super.key,
    required this.child,
    this.scrollKey,
    this.onRefresh,
    this.actionBar,
    this.bottomNav,
  });

  final Widget child;

  /// Keeps the scroll position per page ([PageStorageKey]); a new key starts
  /// at the top.
  final Key? scrollKey;
  final Future<void> Function()? onRefresh;

  /// A bar at the foot of the page (the detail page's "Connect"); it pads
  /// itself clear of the gesture bar when [bottomNav] is null.
  final Widget? actionBar;
  final Widget? bottomNav;

  /// The page's width at most, centred on wide screens.
  static const maxContentWidth = 720.0;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final media = MediaQuery.of(context);
    final safe = media.padding;
    final keyboard = media.viewInsets.bottom;
    // While the keyboard is up, the bars give way to it.
    final bars = keyboard <= 0;
    final hasBottom = bars && (actionBar != null || bottomNav != null);
    Widget scroll = SingleChildScrollView(
      key: scrollKey,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        16 + safe.left,
        12,
        16 + safe.right,
        24 + (hasBottom ? 0 : (keyboard > 0 ? keyboard : safe.bottom)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: maxContentWidth),
          child: child,
        ),
      ),
    );
    final refresh = onRefresh;
    if (refresh != null) {
      scroll = RefreshIndicator(
        key: const ValueKey('macpool-pull-to-refresh'),
        color: t.accent,
        backgroundColor: t.raise,
        edgeOffset: 0,
        onRefresh: refresh,
        child: scroll,
      );
    }
    return ColoredBox(
      color: t.page,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The status bar and a cut-out at the top stay clear of the page.
          SizedBox(key: const ValueKey('macpool-status-bar'), height: safe.top),
          Expanded(child: scroll),
          if (bars && actionBar != null) actionBar!,
          if (bars && bottomNav != null) bottomNav!,
        ],
      ),
    );
  }
}

/// A bar at the foot of a page (`.stickyactions`): its buttons share the
/// width. [padBottom]: it is the last thing on the screen and keeps clear
/// of the gesture bar.
class MobileActionBar extends StatelessWidget {
  const MobileActionBar(
      {super.key, required this.children, this.padBottom = true});

  final List<Widget> children;
  final bool padBottom;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final safe = MediaQuery.paddingOf(context);
    final bottom = padBottom ? safe.bottom : 0.0;
    if (children.isEmpty) return SizedBox(height: bottom);
    return Container(
      key: const ValueKey('macpool-action-bar'),
      padding: EdgeInsets.fromLTRB(
          16 + safe.left, 8, 16 + safe.right, 8 + bottom),
      decoration: BoxDecoration(
        color: t.page,
        border: Border(top: BorderSide(color: t.separator)),
      ),
      child: Row(children: children),
    );
  }
}

/// The bottom navigation (`.bottom`): machines, notifications with the
/// unread count, and "me".
class MobileBottomNav extends StatelessWidget {
  const MobileBottomNav({
    super.key,
    required this.active,
    required this.unread,
    required this.onSelect,
  });

  final MobileTab active;
  final int unread;
  final ValueChanged<MobileTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final s = context.s;
    final safe = MediaQuery.paddingOf(context);
    Widget item(MobileTab tab, MacPoolIconData icon, String label,
            {int counter = 0}) =>
        Expanded(
          child: _NavItem(
            key: ValueKey('macpool-tab-${tab.name}'),
            icon: icon,
            label: label,
            selected: tab == active,
            counter: counter,
            onTap: () => onSelect(tab),
          ),
        );
    return Container(
      key: const ValueKey('macpool-bottom-nav'),
      padding: EdgeInsets.fromLTRB(
          16 + safe.left, 4, 16 + safe.right, 4 + safe.bottom),
      decoration: BoxDecoration(
        color: t.page,
        border: Border(top: BorderSide(color: t.separator)),
      ),
      child: Row(
        children: [
          item(MobileTab.machines, MacPoolIcons.monitor, s[S.navMachines]),
          item(MobileTab.notifications, MacPoolIcons.bell,
              s[S.navNotifications],
              counter: unread),
          item(MobileTab.me, MacPoolIcons.circleUserRound, s[S.navMe]),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.counter,
    required this.onTap,
  });

  final MacPoolIconData icon;
  final String label;
  final bool selected;
  final int counter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final text = context.mpText;
    final count = counter > 99 ? '99+' : '$counter';
    final color = selected ? t.accent : t.textSecondary;
    return Semantics(
      selected: selected,
      child: MpPressable(
        onTap: onTap,
        semanticLabel: counter > 0 ? '$label ($count)' : label,
        builder: (context, hover, pressed) => ExcludeSemantics(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: MacPoolIcon(icon, size: 24, color: color),
                    ),
                    if (counter > 0)
                      Positioned(
                        left: 22,
                        top: -6,
                        child: Container(
                          key: const ValueKey('macpool-tab-badge'),
                          constraints:
                              const BoxConstraints(minWidth: 18, minHeight: 18),
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          decoration: BoxDecoration(
                            color: t.accentFill,
                            borderRadius: BorderRadius.circular(
                                MacPoolMetrics.radiusFull),
                            border: Border.all(color: t.page, width: 1.5),
                          ),
                          alignment: Alignment.center,
                          child: Text(count,
                              style: text.caption.copyWith(
                                  color: t.onAccent,
                                  fontSize: 11,
                                  height: 1.3,
                                  fontWeight: MacPoolMetrics.weightSemibold)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.caption.copyWith(
                        color: color,
                        height: 1.35,
                        fontWeight: selected
                            ? MacPoolMetrics.weightSemibold
                            : MacPoolMetrics.weightNormal)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The head of a page of the phone's own (device code, the parts of "me"):
/// the way back, then the title, as on the detail page (design D6).
class MobilePageHead extends StatelessWidget {
  const MobilePageHead({
    super.key,
    required this.title,
    required this.backLabel,
    required this.onBack,
  });

  final String title;
  final String backLabel;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MpButton(
          key: const ValueKey('macpool-page-back'),
          kind: ButtonKind.quiet,
          label: backLabel,
          icon: MacPoolIcons.arrowLeft,
          onPressed: onBack,
        ),
        const SizedBox(height: 4),
        Semantics(
          header: true,
          child: Text(title, style: context.mpText.title1),
        ),
      ],
    );
  }
}

/// A rounded group of rows (`.profileitem` in a block).
class MobileGroup extends StatelessWidget {
  const MobileGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(MacPoolMetrics.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.only(left: 52),
                child: Container(height: 1, color: t.separator),
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// One row of a [MobileGroup]: an icon, a title with an optional line under
/// it, a value on the right and a chevron (another page) or an arrow (a web
/// page). [onTap] null: greyed out.
class MobileRow extends StatelessWidget {
  const MobileRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.value,
    this.external = false,
    this.semanticLabel,
  });

  final MacPoolIconData icon;
  final String title;
  final String? subtitle;
  final String? value;
  final bool external;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final text = context.mpText;
    final enabled = onTap != null;
    return MpPressable(
      onTap: onTap,
      semanticLabel: semanticLabel ??
          [title, if (value != null) value!, if (subtitle != null) subtitle!]
              .join(', '),
      builder: (context, hover, pressed) => ExcludeSemantics(
        child: Container(
          constraints: BoxConstraints(
              minHeight: MacPoolLayout.touchTarget + 8),
          color: pressed && enabled ? t.hover : null,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              MacPoolIcon(icon,
                  size: 20, color: enabled ? t.text : t.textTertiary),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: text.callout.copyWith(
                            color: enabled ? t.text : t.textTertiary,
                            height: 1.4)),
                    if (subtitle != null)
                      Text(subtitle!, style: text.footnote),
                  ],
                ),
              ),
              if (value != null) ...[
                const SizedBox(width: 12),
                Flexible(
                  child: Text(value!,
                      textAlign: TextAlign.end,
                      style: text.footnote),
                ),
              ],
              const SizedBox(width: 4),
              MacPoolIcon(
                  external ? MacPoolIcons.arrowUpRight : MacPoolIcons.chevronRight,
                  size: 16,
                  color: t.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}
