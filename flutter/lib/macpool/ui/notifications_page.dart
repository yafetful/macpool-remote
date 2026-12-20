import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'format.dart';
import 'icons.dart';
import 'layout.dart';
import 'machine_card.dart';
import 'machine_list.dart';
import 'portal_failure.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

// Notifications (design C1): the list from NotificationsController, newest
// first, grouped by day. The kinds the portal's document asks the client to
// show natively get their own text; every other kind is "view it on the
// web" and opens the portal's notifications page.

/// What one notification says, and where it leads.
@immutable
class NotificationText {
  const NotificationText({
    required this.title,
    required this.body,
    required this.icon,
    this.tone,
  });

  final String title;
  final String body;
  final MacPoolIconData icon;
  final Tone? tone;
}

/// The text of [n]. [order] is the order it refers to, when it is in the
/// list (for the machine's name).
NotificationText notificationText(MacPoolStrings s, PortalNotification n,
    {Order? order, required DateTime now}) {
  final machine = order != null
      ? machineName(s, order)
      : (n.orderId == null
          ? s[S.yourMachine]
          : shortOrderNumber(n.orderId!));
  String f(S key, [Map<String, Object> more = const {}]) =>
      s.f(key, {'machine': machine, ...more});
  switch (n.kind) {
    case NotificationKind.rdHubOn:
      final gift = n.giftGb;
      final base = n.by == NotificationActor.operator
          ? f(S.nRdHubOnByOperator)
          : f(S.nRdHubOnBody);
      return NotificationText(
        title: s[S.nRdHubOnTitle],
        body: gift != null && gift > 0
            ? '$base${s.isZh ? '' : ' '}${s.f(S.nGift, {'gb': gift})}'
            : base,
        icon: MacPoolIcons.zap,
        tone: Tone.info,
      );
    case NotificationKind.rdHubOff:
      return NotificationText(
        title: s[S.nRdHubOffTitle],
        body: f(S.nRdHubOffBody),
        icon: MacPoolIcons.zap,
      );
    case NotificationKind.rdTrafficLow:
      final used = n.usedBytes;
      final total = n.totalBytes;
      return NotificationText(
        title: s[S.trafficLow],
        body: used != null && total != null && total > 0
            ? f(S.nLowBody,
                {'used': formatBytes(used), 'total': formatBytes(total)})
            : f(S.nLowBodyShort),
        icon: MacPoolIcons.zap,
        tone: Tone.warning,
      );
    case NotificationKind.rdTrafficOut:
      return NotificationText(
        title: s[S.trafficExhausted],
        body: f(S.nOutBody),
        icon: MacPoolIcons.zap,
        tone: Tone.danger,
      );
    case NotificationKind.rdTrafficAdded:
      final bytes = n.bytes;
      return NotificationText(
        title: s[S.nAddedTitle],
        body: bytes == null || bytes <= 0
            ? f(S.nAddedBodyShort)
            : f(
                n.by == NotificationActor.operator
                    ? S.nAddedByOperator
                    : S.nAddedBody,
                {'size': formatPackBytes(bytes)}),
        icon: MacPoolIcons.zap,
        tone: Tone.success,
      );
    case NotificationKind.orderDelivered:
      return NotificationText(
        title: s[S.nDeliveredTitle],
        body: f(S.nDeliveredBody),
        icon: MacPoolIcons.circleCheck,
        tone: Tone.success,
      );
    case NotificationKind.orderExpiring:
      final e = n.expiresAt;
      return NotificationText(
        title: s[S.nExpiringTitle],
        body: e == null
            ? f(S.nExpiringBodyShort)
            : f(S.nExpiringBody,
                {'date': formatDate(s, e, now), 'time': formatTime(e)}),
        icon: MacPoolIcons.calendarDays,
        tone: Tone.warning,
      );
    case NotificationKind.orderInGrace:
      return NotificationText(
        title: s[S.nGraceTitle],
        body: f(S.nGraceBody),
        icon: MacPoolIcons.calendarDays,
        tone: Tone.warning,
      );
    case NotificationKind.orderEnded:
      return NotificationText(
        title: s[S.nEndedTitle],
        body: f(S.nEndedBody),
        icon: MacPoolIcons.calendarDays,
      );
    case NotificationKind.machineReconfigured:
      return NotificationText(
        title: s[S.nReconfiguredTitle],
        body: f(S.nReconfiguredBody),
        icon: MacPoolIcons.keyRound,
        tone: Tone.info,
      );
    case NotificationKind.machineReinstalled:
      return NotificationText(
        title: s[S.nReinstalledTitle],
        body: f(S.nReinstalledBody),
        icon: MacPoolIcons.keyRound,
        tone: Tone.info,
      );
    case NotificationKind.passwordReset:
      return NotificationText(
        title: s[S.nPasswordTitle],
        body: f(S.nPasswordBody),
        icon: MacPoolIcons.keyRound,
        tone: Tone.info,
      );
    case NotificationKind.clientSignedIn:
      final parts = [
        n.deviceName ?? s[S.nUnknownDevice],
        if (n.platform != null && n.platform != ClientPlatform.other)
          n.platform!.wire,
        if (n.version != null) n.version!,
      ];
      return NotificationText(
        title: s[S.nSignedInTitle],
        body: s.f(S.nSignedInBody,
            {'device': parts.join(s.isZh ? '，' : ', ')}),
        icon: MacPoolIcons.lockKeyhole,
        tone: Tone.info,
      );
    case NotificationKind.other:
      return NotificationText(
        title: s[S.nOtherTitle],
        body: s[S.nOtherBody],
        icon: MacPoolIcons.bell,
      );
  }
}

enum _Filter { all, unread }

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({
    super.key,
    required this.notifications,
    required this.machines,
    required this.links,
    required this.now,
    required this.onOpenMachine,
    this.notices = const [],
  });

  final NotificationsController notifications;
  final MachinesController machines;
  final PortalLinks links;
  final DateTime Function() now;

  /// Opens the detail page of an order in the list.
  final OrderCallback onOpenMachine;
  final List<Widget> notices;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  var _filter = _Filter.all;

  /// The mark failure the customer dismissed.
  MacPoolApiException? _dismissedMarkFailure;
  late final _portal = PortalOpenTracker<int>(widget.links, () {
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    // Read when the page opens (document section 1); after this frame, as
    // loading notifies its listeners at once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.notifications.load();
    });
  }

  @override
  void dispose() {
    _portal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(
          [widget.notifications, widget.machines, widget.links]),
      builder: (context, _) {
        final n = widget.notifications;
        final now = widget.now();
        final children = <Widget>[
          _head(context, n),
          ...widget.notices,
          ..._body(context, n, now),
        ];
        return Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: Column(
              key: const ValueKey('macpool-notifications'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(height: 24),
                  children[i],
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _head(BuildContext context, NotificationsController n) {
    final s = context.s;
    final text = context.mpText;
    final unread = n.unreadCount ?? 0;
    final anyUnread = unread > 0 || n.entries.any((e) => !e.read);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 8,
      children: [
        Semantics(
            header: true, child: Text(s[S.notifTitle], style: text.title1)),
        if (n.status == NotificationListStatus.ready && anyUnread)
          MpButton(
            key: const ValueKey('macpool-mark-all-read'),
            kind: ButtonKind.text,
            icon: MacPoolIcons.checkCheck,
            label: s[S.markAllRead],
            onPressed: () => n.markAllRead(),
          ),
      ],
    );
  }

  List<Widget> _body(
      BuildContext context, NotificationsController n, DateTime now) {
    final s = context.s;
    switch (n.status) {
      case NotificationListStatus.idle:
      case NotificationListStatus.loading:
        return [
          Semantics(
            label: s[S.loadingNotifications],
            child: const Column(
              key: ValueKey('macpool-notifications-loading'),
              children: [
                MpLineSkeleton(),
                SizedBox(height: 12),
                MpLineSkeleton(),
                SizedBox(height: 12),
                MpLineSkeleton(),
              ],
            ),
          ),
        ];
      case NotificationListStatus.failed:
        return [
          EmptyStateBlock(
            key: const ValueKey('macpool-notifications-failed'),
            icon: MacPoolIcons.cloudOff,
            title: s[S.notifErrorTitle],
            body: switch (n.lastFailure?.kind) {
              ApiFailureKind.network => s[S.notifErrorNetwork],
              ApiFailureKind.serviceUnavailable => s[S.notifErrorService],
              _ => s[S.notifErrorOther],
            },
            action: MpButton(
              label: s[S.retryNow],
              icon: MacPoolIcons.refreshCw,
              busy: n.loading,
              onPressed: () => n.load(),
            ),
          ),
        ];
      case NotificationListStatus.ready:
        break;
    }

    final all = n.entries;
    final out = <Widget>[];
    if (all.isEmpty) {
      if (n.isStale) out.add(_staleNote(context, n, now));
      out.add(EmptyStateBlock(
        key: const ValueKey('macpool-notifications-empty'),
        icon: MacPoolIcons.bellOff,
        title: s[S.notifEmptyTitle],
        body: s[S.notifEmptyBody],
        action: const SizedBox.shrink(),
      ));
      return out;
    }

    final unreadCount = all.where((e) => !e.read).length;
    out.add(Align(
      alignment: Alignment.centerLeft,
      child: MpSegmented<_Filter>(
        segments: [
          MpSegment(_Filter.all, s[S.filterAll],
              key: const ValueKey('macpool-filter-all')),
          MpSegment(_Filter.unread, s.f(S.filterUnread, {'n': unreadCount}),
              key: const ValueKey('macpool-filter-unread')),
        ],
        value: _filter,
        onChanged: (f) => setState(() => _filter = f),
      ),
    ));
    if (n.isStale) out.add(_staleNote(context, n, now));
    final markFailure = n.lastMarkFailure;
    if (markFailure != null && !identical(markFailure, _dismissedMarkFailure)) {
      out.add(MpNote(
        key: const ValueKey('macpool-mark-failed'),
        tone: Tone.warning,
        icon: MacPoolIcons.triangleAlert,
        actions: [
          MpIconButton(
            icon: MacPoolIcons.x,
            label: s[S.dismiss],
            size: 24,
            iconSize: 14,
            color: context.mp.warning,
            onPressed: () =>
                setState(() => _dismissedMarkFailure = markFailure),
          ),
        ],
        child: Text(s[S.notifMarkFailed]),
      ));
    }
    final failure = _portal.noteFor(0);
    if (failure != null) out.add(failure);

    final shown = _filter == _Filter.all
        ? all
        : all.where((e) => !e.read).toList(growable: false);
    if (shown.isEmpty) {
      out.add(EmptyStateBlock(
        key: const ValueKey('macpool-notifications-none-unread'),
        icon: MacPoolIcons.bellOff,
        title: s[S.notifNoUnreadTitle],
        body: '',
        action: MpButton(
          kind: ButtonKind.text,
          label: s[S.showAll],
          onPressed: () => setState(() => _filter = _Filter.all),
        ),
      ));
      return out;
    }

    // Grouped by local day.
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final groups = <String, List<NotificationEntry>>{};
    for (final e in shown) {
      final t = e.notification.createdAt.toLocal();
      final day = DateTime(t.year, t.month, t.day);
      final label = !day.isBefore(today)
          ? s[S.today]
          : !day.isBefore(yesterday)
              ? s[S.yesterday]
              : s[S.earlier];
      groups.putIfAbsent(label, () => []).add(e);
    }
    for (final g in groups.entries) {
      out.add(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(g.key, style: context.mpText.headline),
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < g.value.length; i++) ...[
            if (i > 0) const MpSeparator(),
            _event(context, g.value[i], now, today, yesterday),
          ],
        ],
      ));
    }
    return out;
  }

  Widget _staleNote(
      BuildContext context, NotificationsController n, DateTime now) {
    final s = context.s;
    final last = n.lastSuccessAt;
    return MpNote(
      key: const ValueKey('macpool-notifications-stale'),
      tone: Tone.warning,
      icon: MacPoolIcons.triangleAlert,
      actions: [
        MpNoteAction(
          key: const ValueKey('macpool-notifications-retry'),
          label: s[S.retryNow],
          onPressed: n.loading ? null : () => n.load(),
        ),
      ],
      child: Text(s.f(S.notifStale,
          {'time': last == null ? '–' : formatMoment(s, last, now)})),
    );
  }

  String _when(MacPoolStrings s, DateTime created, DateTime now,
      DateTime today, DateTime yesterday) {
    final t = created.toLocal();
    final day = DateTime(t.year, t.month, t.day);
    if (!day.isBefore(today)) return formatAgo(s, created, now);
    if (!day.isBefore(yesterday)) {
      return s.f(S.yesterdayAt, {'time': formatTime(t)});
    }
    return formatDate(s, t, now);
  }

  Widget _event(BuildContext context, NotificationEntry e, DateTime now,
      DateTime today, DateTime yesterday) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final n = e.notification;
    final orderId = n.orderId;
    final machineEntry =
        orderId == null ? null : widget.machines.entry(orderId);
    final info =
        notificationText(s, n, order: machineEntry?.order, now: now);
    final unread = !e.read;

    // Where the row leads.
    Widget? action;
    VoidCallback? open;
    if (!e.shownNatively) {
      final path = e.webPath ?? WebPaths.notifications;
      open = () => _portal.open(path, 0);
      action = MpButton(
        key: ValueKey('macpool-notification-web-${e.id}'),
        kind: ButtonKind.text,
        label: s[S.openOnWeb],
        semanticLabel: '${s[S.openOnWeb]} (${s[S.opensInBrowser]})',
        trailingIcon: MacPoolIcons.arrowUpRight,
        busy: widget.links.pendingPath == path,
        onPressed: () {
          widget.notifications.markRead(e.id);
          open!();
        },
      );
    } else if (n.kind == NotificationKind.clientSignedIn) {
      open = () => _portal.open(WebPaths.devices, 0);
      action = MpButton(
        key: ValueKey('macpool-notification-devices-${e.id}'),
        kind: ButtonKind.text,
        label: s[S.manageDevices],
        semanticLabel: '${s[S.manageDevices]} (${s[S.opensInBrowser]})',
        trailingIcon: MacPoolIcons.arrowUpRight,
        busy: widget.links.pendingPath == WebPaths.devices,
        onPressed: () {
          widget.notifications.markRead(e.id);
          open!();
        },
      );
    } else if (machineEntry != null) {
      open = () => widget.onOpenMachine(machineEntry.order);
      action = MpButton(
        key: ValueKey('macpool-notification-machine-${e.id}'),
        kind: ButtonKind.text,
        label: s[S.viewMachine],
        onPressed: () {
          widget.notifications.markRead(e.id);
          open!();
        },
      );
    }

    final title = Text(info.title,
        style: text.callout.copyWith(
            fontWeight: unread
                ? MacPoolMetrics.weightSemibold
                : MacPoolMetrics.weightNormal));
    return MpPressable(
      key: ValueKey('macpool-notification-${e.id}'),
      // A click marks it read (an unread one), and follows its link.
      onTap: () {
        widget.notifications.markRead(e.id);
        open?.call();
      },
      semanticLabel: unread
          ? '${s[S.unreadMark]}: ${info.title}'
          : info.title,
      builder: (context, hover, pressed) => Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        decoration: BoxDecoration(
          color: hover ? t.hover : null,
          borderRadius: BorderRadius.circular(MacPoolMetrics.radiusXs),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MpEmblem(icon: info.icon, tone: info.tone, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        // A phone: the unread dot follows the title's last
                        // word instead of wrapping onto a line of its own.
                        child: context.mpLayout.phone
                            ? Text.rich(
                                TextSpan(children: [
                                  TextSpan(text: info.title),
                                  if (unread)
                                    WidgetSpan(
                                      alignment: PlaceholderAlignment.middle,
                                      child: Padding(
                                        padding: const EdgeInsets.only(left: 8),
                                        child: MpDot(
                                            key: ValueKey(
                                                'macpool-unread-${e.id}'),
                                            color: t.accent),
                                      ),
                                    ),
                                ]),
                                style: title.style,
                              )
                            : Wrap(
                                spacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  title,
                                  if (unread)
                                    MpDot(
                                        key: ValueKey('macpool-unread-${e.id}'),
                                        color: t.accent),
                                ],
                              ),
                      ),
                      const SizedBox(width: 12),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                            _when(s, n.createdAt, now, today, yesterday),
                            style: text.caption),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(info.body,
                      style: text.footnote.copyWith(color: t.textSecondary)),
                  if (action != null) ...[
                    const SizedBox(height: 4),
                    action,
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
