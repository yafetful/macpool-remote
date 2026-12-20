import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'acceleration.dart';
import 'art.dart';
import 'format.dart';
import 'icons.dart';
import 'layout.dart';
import 'strings.dart';
import 'theme.dart';
import 'traffic_purchase.dart';
import 'widgets.dart';

// One machine of the list (design B1). What can be done with the machine
// comes from the API layer's MachineView only; this file decides how it
// looks.

typedef OrderCallback = void Function(Order order);
typedef AccelerationCallback = void Function(Order order, bool on);

/// Expiry within this time: "expiring soon" (the design's state table).
const kExpiringSoon = Duration(hours: 48);

/// Remaining traffic below this share of the total: "running low".
const kLowTrafficShare = 0.2;

/// The main action of a machine (the card's right side, the phone's action
/// bar on the detail page).
enum MachinePrimaryAction {
  /// Nothing.
  none,

  /// "Connect" ([MachineStatus.canConnect]).
  connect,

  /// "Connect", greyed out: the machine is there but cannot be reached now
  /// (moving, on hold, reconfiguring, no connection details).
  connectDisabled,

  /// "Buy data": the traffic is used up and buying is possible.
  buy,

  /// "Use another tool".
  otherTool,
}

/// What a machine's controls offer, from its [MachineView] and its "Buy
/// data" entry only.
@immutable
class MachineActions {
  const MachineActions({
    required this.primary,
    this.buyLink = false,
    this.otherToolLink = false,
  });

  final MachinePrimaryAction primary;

  /// "Buy data" as a quiet link (traffic remains, buying possible).
  final bool buyLink;

  /// "Use another tool" as a quiet link next to "Buy data" as the main
  /// action.
  final bool otherToolLink;
}

/// The controls of [entry]. [buy]: its "Buy data" entry ([buyEntryOf]),
/// null when there is no way to buy.
MachineActions machineActionsOf(MachineEntry entry, BuyEntry? buy) {
  final view = entry.view;
  final canBuy = buy?.enabled ?? false;
  final emphasised = canBuy && buy!.emphasised;
  var primary = switch (view.status) {
    MachineStatus.canConnect => MachinePrimaryAction.connect,
    MachineStatus.moving ||
    MachineStatus.onHold ||
    MachineStatus.reconfiguring ||
    MachineStatus.noAccess =>
      MachinePrimaryAction.connectDisabled,
    _ => MachinePrimaryAction.none,
  };
  var otherLink = false;
  if (emphasised) {
    primary = MachinePrimaryAction.buy;
    otherLink = view.otherTools != OtherTools.none;
  }
  if (primary == MachinePrimaryAction.none &&
      view.otherTools != OtherTools.none) {
    primary = MachinePrimaryAction.otherTool;
  }
  return MachineActions(
    primary: primary,
    buyLink: canBuy && !emphasised,
    otherToolLink: otherLink,
  );
}

class MachineCard extends StatelessWidget {
  const MachineCard({
    super.key,
    required this.entry,
    required this.now,
    required this.stale,
    required this.onConnect,
    required this.onUseOtherTool,
    required this.onToggleAcceleration,
    this.progress,
    this.onDismissProgress,
    this.primaryConnect = true,
    this.offer,
    this.onBuyTraffic,
    this.onOpenDetails,
  });

  final MachineEntry entry;
  final DateTime now;

  /// The list is not from the last read: actions that need the portal are
  /// unavailable. Connecting still works on the cached details.
  final bool stale;
  final AccelerationProgress? progress;
  final VoidCallback? onDismissProgress;

  /// Draw "Connect" as the filled button (the first machine that can
  /// connect); the others use the soft style.
  final bool primaryConnect;

  /// What can be bought for this machine
  /// ([TrafficPurchaseController.offerFor]). Null: no way to buy.
  final PackOffer? offer;
  final OrderCallback onConnect;
  final OrderCallback onUseOtherTool;
  final AccelerationCallback onToggleAcceleration;

  /// Opens the buy page. Null: no way to buy.
  final OrderCallback? onBuyTraffic;

  /// Opens the detail page (the name and the chevron button). Null: no
  /// way to the details.
  final OrderCallback? onOpenDetails;

  Order get order => entry.order;
  MachineView get view => entry.view;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final s = context.s;
    final badge = _badge(s);
    final usedUp = view.status == MachineStatus.trafficExhausted &&
        (order.rdHub?.traffic?.totalBytes ?? 0) > 0;
    final edge = view.status == MachineStatus.onHold || usedUp
        ? t.danger
        : badge.$2 == Tone.warning
            ? t.warning
            : null;
    final faded = view.status == MachineStatus.history ||
        view.status == MachineStatus.onHold;

    final flow = _flow(context);
    final controls = _controls(context);
    final phone = context.mpLayout.phone;

    Widget card = Semantics(
      container: true,
      label: _name(s),
      child: Container(
        key: ValueKey('macpool-machine-${order.id}'),
        // The design's `.android .machine`: 16 on a phone.
        padding: EdgeInsets.all(phone ? 16 : 20),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(MacPoolMetrics.radiusLg),
          border: edge == null ? null : Border.all(color: edge),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _unit(context, badge, faded),
                const SizedBox(height: 8),
                _facts(context),
                if (flow != null) ...[const SizedBox(height: 8), flow],
              ],
            ),
            if (controls != null) ...[const SizedBox(height: 8), controls],
          ],
        ),
      ),
    );
    // A phone: a tap on the card outside its controls opens the details.
    final open = onOpenDetails;
    if (phone && open != null) {
      card = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => open(order),
        child: card,
      );
    }
    return card;
  }

  String _name(MacPoolStrings s) => machineName(s, order);

  (String, Tone) _badge(MacPoolStrings s) => machineBadge(s, entry, now);

  Widget _unit(BuildContext context, (String, Tone) badge, bool faded) {
    final text = context.mpText;
    // A phone: 64 wide, 48 on the narrowest screens (the design's
    // `.android .machine .mini`).
    final art = !context.mpLayout.phone
        ? 72.0
        : MediaQuery.sizeOf(context).width <= 360
            ? 48.0
            : 64.0;
    Widget unit(bool badgeBelow) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MacMiniArt(width: art, faded: faded),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _nameLink(context),
                  const SizedBox(height: 4),
                  Text(shortOrderNumber(order.id),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.mono(MacPoolMetrics.textFootnote,
                          color: context.mp.textSecondary)),
                  if (badgeBelow) ...[
                    const SizedBox(height: 8),
                    MpBadge(label: badge.$1, tone: badge.$2, wrap: true),
                  ],
                ],
              ),
            ),
            if (!badgeBelow) ...[
              const SizedBox(width: 12),
              MpBadge(label: badge.$1, tone: badge.$2),
            ],
          ],
        );
    if (!context.mpLayout.phone) return unit(false);
    // A phone: the badge goes under the order number where the name would
    // be squeezed (narrow screens, larger text). (No LayoutBuilder: the
    // two-column grid measures the cards' intrinsic height.)
    return unit(MediaQuery.sizeOf(context).width < 380 ||
        MediaQuery.textScalerOf(context).scale(14) > 15);
  }

  Widget _nameLink(BuildContext context) {
    final style = context.mpText.headline;
    final open = onOpenDetails;
    if (open == null) {
      return Text(_name(context.s),
          maxLines: 2, overflow: TextOverflow.ellipsis, style: style);
    }
    return MpPressable(
      key: ValueKey('macpool-name-${order.id}'),
      onTap: () => open(order),
      semanticLabel: '${context.s[S.viewDetails]}: ${_name(context.s)}',
      builder: (context, hover, pressed) => ExcludeSemantics(
        child: Text(_name(context.s),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(
                decoration: hover ? TextDecoration.underline : null,
                decorationColor: style.color)),
      ),
    );
  }

  /// Presence, then the key fact. The fact wraps in the space left, so
  /// that the separator never ends a line.
  Widget _facts(BuildContext context) {
    final s = context.s;
    final t = context.mp;
    final style = context.mpText.footnote;
    Widget? presenceWidget;

    if (order.state.hasMachine) {
      final presence = order.presence;
      final (String label, Tone tone) = switch (presence?.state) {
        PresenceState.online || PresenceState.seen => (
            s[S.presenceOnline],
            Tone.success
          ),
        PresenceState.maybeOffline => (
            s[S.presenceMaybeOffline],
            Tone.warning
          ),
        _ => (s[S.presenceUnknown], Tone.neutral),
      };
      var text = label;
      final seen = presence?.lastSeenAt;
      if (presence?.state == PresenceState.maybeOffline && seen != null) {
        text = '$label · ${s.f(S.lastSeen, {'ago': formatAgo(s, seen, now)})}';
      }
      presenceWidget = Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Centred on the first line (13px text, line height 1.6; on a
          // phone, at the system's text size).
          Padding(
            padding: EdgeInsets.only(
                top: context.mpLayout.phone
                    ? (MediaQuery.textScalerOf(context).scale(13) * 1.6 - 6) / 2
                    : 7),
            child: MpDot(color: tone.ink(t)),
          ),
          const SizedBox(width: 8),
          Flexible(
              child: Text(text, style: style.copyWith(color: tone.ink(t)))),
        ],
      );
    }

    final fact = _fact(s);
    final factWidget = fact == null
        ? null
        : Text(fact.$1,
            style: fact.$2 == null
                ? style
                : style.copyWith(color: fact.$2!.ink(t)));

    // A phone: presence and fact one under the other when they would not
    // share a line without breaking up (the long presence text, larger
    // text).
    if (context.mpLayout.phone &&
        presenceWidget != null &&
        factWidget != null &&
        (order.presence?.state == PresenceState.maybeOffline ||
            MediaQuery.textScalerOf(context).scale(14) > 15)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [presenceWidget, const SizedBox(height: 2), factWidget],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Capped, so that a long presence text wraps instead of pushing the
        // fact out.
        if (presenceWidget != null)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
            child: presenceWidget,
          ),
        if (presenceWidget != null && factWidget != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 5, 12, 0),
            child: Container(width: 1, height: 12, color: t.line),
          ),
        if (factWidget != null) Expanded(child: factWidget),
      ],
    );
  }

  (String, Tone?)? _fact(MacPoolStrings s) => machineFact(s, entry, now);

  /// The acceleration part: state, traffic, progress of a switch.
  Widget? _flow(BuildContext context) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final lines = <Widget>[];

    Widget line(MacPoolIconData? icon, String label,
        {Color? color, Widget? trailing, bool spinner = false}) {
      final c = color ?? t.text;
      // A phone: the trailing part goes to the next line when both do not
      // fit.
      if (trailing != null && context.mpLayout.phone) {
        return Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (spinner)
                  MpSpinner(size: 16, color: c)
                else if (icon != null)
                  MacPoolIcon(icon, size: 16, color: c, strokeWidth: 2),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(label, style: text.footnote.copyWith(color: c)),
                ),
              ],
            ),
            trailing,
          ],
        );
      }
      return Row(
        children: [
          if (spinner)
            MpSpinner(size: 16, color: c)
          else if (icon != null)
            MacPoolIcon(icon, size: 16, color: c, strokeWidth: 2),
          const SizedBox(width: 4),
          Expanded(
            child: Text(label, style: text.footnote.copyWith(color: c)),
          ),
          if (trailing != null) trailing,
        ],
      );
    }

    Widget sub(String label) =>
        Text(label, style: text.footnote.copyWith(color: t.textSecondary));

    Widget remaining(int bytes, Color color) => Text.rich(
          TextSpan(children: [
            TextSpan(text: '${s[S.remaining]} '),
            TextSpan(
              text: formatBytes(bytes),
              style: text.callout.copyWith(
                  color: color, fontWeight: MacPoolMetrics.weightSemibold),
            ),
          ]),
          style: text.footnote.copyWith(color: color),
        );

    List<Widget> meter(RdTraffic traffic, Tone? tone) => [
          const SizedBox(height: 4),
          MpMeter(
            fraction: traffic.totalBytes <= 0
                ? 1
                : traffic.usedBytes / traffic.totalBytes,
            tone: tone,
          ),
          const SizedBox(height: 4),
          Text(
            s.f(S.usedOfTotal, {
              'used': formatBytes(traffic.usedBytes),
              'total': formatBytes(traffic.totalBytes),
            }),
            style: text.caption,
          ),
        ];

    final traffic = order.rdHub?.traffic;
    switch (view.status) {
      case MachineStatus.canConnect:
        if (traffic == null) {
          lines.add(line(MacPoolIcons.zap, s[S.accelerated]));
        } else {
          final low = traffic.totalBytes > 0 &&
              traffic.remainingBytes < traffic.totalBytes * kLowTrafficShare;
          final color = low ? t.warning : t.text;
          lines.add(line(MacPoolIcons.zap,
              low ? s[S.trafficLow] : s[S.accelerated],
              color: color,
              trailing: remaining(traffic.remainingBytes, color)));
          lines.addAll(meter(traffic, low ? Tone.warning : null));
        }
      case MachineStatus.trafficExhausted:
        if (traffic == null || traffic.totalBytes <= 0) {
          lines.add(
              line(MacPoolIcons.zap, s[S.trafficNone], color: t.warning));
        } else {
          lines.add(line(MacPoolIcons.zap, s[S.trafficExhausted],
              color: t.danger,
              trailing: remaining(traffic.remainingBytes, t.danger)));
          lines.addAll(meter(traffic, Tone.danger));
        }
      case MachineStatus.accelerationOff:
        lines.add(line(MacPoolIcons.zap, s[S.notAccelerated]));
        lines.add(sub(s[S.accelOffHint]));
      case MachineStatus.switchingOn:
        lines.add(line(null, s[S.switchingOnHint], spinner: true));
      case MachineStatus.switchingOff:
        lines.add(line(null, s[S.switchingOffHint], spinner: true));
      case MachineStatus.noAcceleration:
        lines.add(line(MacPoolIcons.zap, s[S.notAccelerated]));
        lines.add(sub(s[S.noAccelHint]));
      case MachineStatus.moving:
        lines.add(line(MacPoolIcons.lockKeyhole, s[S.accelErrorMoving],
            color: t.textSecondary));
      case MachineStatus.onHold:
        lines.add(line(MacPoolIcons.lockKeyhole, s[S.accelErrorOnHold],
            color: t.textSecondary));
      case MachineStatus.noAccess:
        lines.add(line(MacPoolIcons.info, s[S.noAccessFact],
            color: t.textSecondary));
      case MachineStatus.reconfiguring:
      case MachineStatus.queued:
      case MachineStatus.provisioning:
      case MachineStatus.history:
      case MachineStatus.unknownState:
      case MachineStatus.notAMachine:
        break;
    }

    // Which other tools work, from the API layer.
    switch (view.otherTools) {
      case OtherTools.uuOnly:
        lines.add(sub(s[S.otherToolsUu]));
      case OtherTools.uuAndRustDesk:
        lines.add(sub(s[S.otherToolsUuRustDesk]));
      case OtherTools.none:
        break;
    }

    final p = progress;
    if (p != null) {
      switch (p.phase) {
        case AccelerationPhase.requesting:
        case AccelerationPhase.waiting:
          lines.add(line(null, p.targetOn ? s[S.turningOn] : s[S.turningOff],
              spinner: true, color: t.accent));
        case AccelerationPhase.timedOut:
          lines.add(line(MacPoolIcons.clock3, s[S.switchTimedOut],
              color: t.warning, trailing: _dismiss(context)));
        case AccelerationPhase.failed:
          lines.add(line(
              MacPoolIcons.circleAlert, accelerationErrorText(s, p.error),
              color: t.danger, trailing: _dismiss(context)));
        case AccelerationPhase.settled:
          lines.add(line(
              MacPoolIcons.circleCheck,
              p.targetOn ? s[S.settledOnShort] : s[S.settledOffShort],
              color: t.success,
              trailing: _dismiss(context)));
        case AccelerationPhase.changedElsewhere:
          lines.add(line(MacPoolIcons.info, s[S.switchChangedElsewhere],
              color: t.textSecondary, trailing: _dismiss(context)));
      }
    }

    if (lines.isEmpty) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < lines.length; i++) ...[
          if (i > 0 && lines[i] is! SizedBox && lines[i - 1] is! SizedBox)
            const SizedBox(height: 4),
          lines[i],
        ],
      ],
    );
  }

  Widget? _dismiss(BuildContext context) {
    final cb = onDismissProgress;
    if (cb == null) return null;
    return MpIconButton(
      icon: MacPoolIcons.x,
      label: context.s[S.dismiss],
      size: 24,
      iconSize: 14,
      onPressed: cb,
    );
  }

  /// The toggle and buying on the left, the primary action on the right.
  Widget? _controls(BuildContext context) {
    final s = context.s;
    final t = context.mp;
    final left = <Widget>[];
    Widget? right;

    if (view.showToggle) {
      final hub = order.rdHub;
      final busy = progress?.inProgress ?? false;
      final on = busy ? progress!.targetOn : (hub?.on ?? false);
      final enabled = view.toggleEnabled && !stale && !busy;
      final tip = stale
          ? s[S.accelStale]
          : !view.toggleEnabled
              ? s[S.accelUnavailableNow]
              : null;
      left.add(Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MpSwitch(
            key: ValueKey('macpool-accel-${order.id}'),
            value: on,
            label: s[S.accelerationLabel],
            tooltip: tip,
            onChanged:
                enabled ? (v) => onToggleAcceleration(order, v) : null,
          ),
          const SizedBox(width: 8),
          Text(s[S.accelerationLabel],
              style: context.mpText.footnote.copyWith(
                  color: enabled ? t.text : t.textSecondary)),
        ],
      ));
    }

    // Buying: a link while traffic remains, the main action once it is
    // used up. Shown only when buying is possible now; why it is not is
    // said on the detail page.
    final o = offer;
    final buy = onBuyTraffic;
    final actions = machineActionsOf(
        entry, o == null || buy == null ? null : buyEntryOf(o, entry));
    if (actions.buyLink) {
      left.add(MpButton(
        key: ValueKey('macpool-buy-${order.id}'),
        kind: ButtonKind.text,
        label: s[S.buyTraffic],
        icon: MacPoolIcons.shoppingBag,
        onPressed: () => buy!(order),
      ));
    }

    switch (actions.primary) {
      case MachinePrimaryAction.connect:
        right = MpButton(
          key: ValueKey('macpool-connect-${order.id}'),
          label: s[S.connect],
          icon: MacPoolIcons.monitorUp,
          kind: primaryConnect ? ButtonKind.primary : ButtonKind.soft,
          minWidth: 108,
          onPressed: () => onConnect(order),
        );
      case MachinePrimaryAction.connectDisabled:
        right = MpButton(
          key: ValueKey('macpool-connect-${order.id}'),
          label: s[S.connect],
          icon: MacPoolIcons.monitorUp,
          minWidth: 108,
          onPressed: null,
        );
      case MachinePrimaryAction.buy:
        right = MpButton(
          key: ValueKey('macpool-buy-${order.id}'),
          label: s[S.buyTraffic],
          icon: MacPoolIcons.shoppingBag,
          onPressed: () => buy!(order),
        );
      case MachinePrimaryAction.otherTool:
        right = MpButton(
          key: ValueKey('macpool-other-${order.id}'),
          label: s[S.useOtherTool],
          kind: ButtonKind.soft,
          trailingIcon: MacPoolIcons.arrowRight,
          onPressed: () => onUseOtherTool(order),
        );
      case MachinePrimaryAction.none:
        break;
    }
    if (actions.otherToolLink) {
      left.add(MpButton(
        key: ValueKey('macpool-other-${order.id}'),
        kind: ButtonKind.text,
        label: s[S.useOtherTool],
        trailingIcon: MacPoolIcons.arrowRight,
        onPressed: () => onUseOtherTool(order),
      ));
    }

    final open = onOpenDetails;
    if (open != null) {
      final details = MpIconButton(
        key: ValueKey('macpool-details-${order.id}'),
        icon: MacPoolIcons.chevronRight,
        label: '${s[S.viewDetails]}: ${_name(s)}',
        filled: true,
        size: 36,
        onPressed: () => open(order),
      );
      right = right == null
          ? details
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // A phone: the button gives way rather than overflow.
                if (context.mpLayout.phone) Flexible(child: right) else right,
                const SizedBox(width: 8),
                details,
              ],
            );
    }

    if (left.isEmpty && right == null) return null;
    // A phone: the switch and the links on one line, the main action at
    // the right under them (it would not fit beside them).
    if (context.mpLayout.phone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (left.isNotEmpty)
            Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: left,
            ),
          if (left.isNotEmpty && right != null) const SizedBox(height: 8),
          if (right != null) Align(alignment: Alignment.centerRight, child: right),
        ],
      );
    }
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        if (left.isNotEmpty)
          Wrap(
            spacing: 16,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: left,
          )
        else
          const SizedBox.shrink(),
        if (right != null) right,
      ],
    );
  }
}

/// The machine's name: the plan name in the UI language, else the plan
/// code.
String machineName(MacPoolStrings s, Order order) =>
    planDisplayName(order, zh: s.isZh);

/// The term of an active order ends within [kExpiringSoon].
bool isExpiringSoon(Order order, DateTime now) {
  final e = order.expiresAt;
  return order.state == OrderState.active &&
      e != null &&
      e.difference(now) < kExpiringSoon;
}

/// The status badge of a machine (card and detail page).
(String, Tone) machineBadge(
    MacPoolStrings s, MachineEntry entry, DateTime now) {
  final order = entry.order;
  final view = entry.view;
  switch (view.status) {
    case MachineStatus.moving:
      return (s[S.badgeMoving], Tone.info);
    case MachineStatus.onHold:
      return (s[S.badgeOnHold], Tone.danger);
    case MachineStatus.reconfiguring:
      return order.reinstalling
          ? (s[S.badgeReinstalling], Tone.info)
          : (s[S.badgeReconfiguring], Tone.info);
    case MachineStatus.queued:
      return (s[S.badgeQueued], Tone.info);
    case MachineStatus.provisioning:
      return (s[S.badgeProvisioning], Tone.info);
    case MachineStatus.unknownState:
    case MachineStatus.notAMachine:
      return (s[S.badgeUnknown], Tone.neutral);
    case MachineStatus.history:
      return switch (order.state) {
        OrderState.cancelled => (s[S.badgeCancelled], Tone.neutral),
        OrderState.refundPending => (s[S.badgeRefundPending], Tone.info),
        _ => (s[S.badgeEnded], Tone.neutral),
      };
    case MachineStatus.noAccess:
    case MachineStatus.noAcceleration:
    case MachineStatus.accelerationOff:
    case MachineStatus.switchingOn:
    case MachineStatus.switchingOff:
    case MachineStatus.canConnect:
    case MachineStatus.trafficExhausted:
      if (order.endsAt != null) return (s[S.badgeEnding], Tone.warning);
      if (order.state == OrderState.grace) {
        return (s[S.badgeGrace], Tone.warning);
      }
      if (isExpiringSoon(order, now)) return (s[S.badgeExpiring], Tone.warning);
      return (s[S.badgeActive], Tone.success);
  }
}

/// The one key fact for the order's state, with its tone if not plain.
(String, Tone?)? machineFact(
    MacPoolStrings s, MachineEntry entry, DateTime now) {
  final order = entry.order;
  final view = entry.view;
  String date(DateTime d) => formatDate(s, d, now);
  switch (view.status) {
    case MachineStatus.moving:
      return (s[S.movingFact], null);
    case MachineStatus.onHold:
      return (s[S.holdFact], Tone.danger);
    case MachineStatus.reconfiguring:
      return (
        order.reinstalling ? s[S.reinstallingFact] : s[S.reconfiguringFact],
        null
      );
    case MachineStatus.queued:
      return (s[S.queuedFact], null);
    case MachineStatus.provisioning:
      return (s[S.provisioningFact], null);
    case MachineStatus.unknownState:
    case MachineStatus.notAMachine:
      return (s[S.unknownFact], null);
    case MachineStatus.history:
      final e = order.expiresAt;
      return switch (order.state) {
        OrderState.cancelled => (s[S.cancelledFact], null),
        OrderState.refundPending => (s[S.refundFact], null),
        _ => e == null ? null : (s.f(S.endedOn, {'date': date(e)}), null),
      };
    case MachineStatus.noAccess:
    case MachineStatus.noAcceleration:
    case MachineStatus.accelerationOff:
    case MachineStatus.switchingOn:
    case MachineStatus.switchingOff:
    case MachineStatus.canConnect:
    case MachineStatus.trafficExhausted:
      final ends = order.endsAt;
      if (ends != null) {
        return (
          s.f(S.endsAt, {'date': date(ends), 'time': formatTime(ends)}),
          Tone.warning
        );
      }
      if (order.state == OrderState.grace) {
        final g = order.graceEndsAt ?? order.expiresAt;
        if (g == null) return null;
        return (
          s.f(S.graceEndsAt, {'date': date(g), 'time': formatTime(g)}),
          Tone.warning
        );
      }
      final e = order.expiresAt;
      if (e == null) return null;
      if (isExpiringSoon(order, now)) {
        return (
          s.f(S.expiresAt, {'date': date(e), 'time': formatTime(e)}),
          Tone.warning
        );
      }
      return (s.f(S.expiresOn, {'date': date(e)}), null);
  }
}
