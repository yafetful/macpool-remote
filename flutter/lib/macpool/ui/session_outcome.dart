import 'package:flutter/material.dart' show SelectableText;
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'icons.dart';
import 'machine_card.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

// "Could not connect" (design B4) and "the session ended" (design B11): a
// panel over the main window, on top of the machine's detail page, shown
// when a session window closed after an error. Why, and what the customer
// can do next, comes from SessionOutcomeController; RustDesk's own dialog in
// the session window stays as upstream shows it. The content
// ([sessionOutcomeParts]) is shared with the phone's sheet.

/// RustDesk's reason as a short sentence.
String upstreamFailureText(MacPoolStrings s, UpstreamFailure f) => switch (f) {
      UpstreamFailure.offline => s[S.upOffline],
      UpstreamFailure.idNotFound => s[S.upIdNotFound],
      UpstreamFailure.relayUnreachable => s[S.upRelay],
      UpstreamFailure.timeout => s[S.upTimeout],
      UpstreamFailure.wrongPassword => s[S.upWrongPassword],
      UpstreamFailure.refused => s[S.upRefused],
      UpstreamFailure.other => s[S.upOther],
    };

/// Why the order no longer allows connecting, in the words of the card and
/// the detail page. [entry] is the order as last read; [status] is used
/// when the order is not in the list.
String blockedText(
    MacPoolStrings s, MachineEntry? entry, MachineStatus? status) {
  final order = entry?.order;
  final view = entry?.view;
  switch (view?.status ?? status) {
    case MachineStatus.accelerationOff:
      return (view?.toggleEnabled ?? true)
          ? s[S.noteAccelOff]
          : s[S.noteAccelOffLocked];
    case MachineStatus.switchingOn:
      return s[S.noteSwitchingOn];
    case MachineStatus.switchingOff:
      return s[S.noteSwitchingOff];
    case MachineStatus.noAcceleration:
      return s[S.noteNoAccel];
    case MachineStatus.moving:
      return s[S.noteMoving];
    case MachineStatus.onHold:
      return switch (order?.holdReason) {
        HoldReason.machineUnenrolled => s[S.holdUnenrolled],
        HoldReason.reconfigureFailed => s[S.holdReconfigureFailed],
        _ => s[S.holdFact],
      };
    case MachineStatus.reconfiguring:
      return (order?.reinstalling ?? false)
          ? s[S.noteReinstalling]
          : s[S.noteReconfiguring];
    case MachineStatus.noAccess:
      return s[S.noteNoAccess];
    case MachineStatus.queued:
      return s[S.noteQueued];
    case MachineStatus.provisioning:
      return s[S.noteProvisioning];
    case MachineStatus.history:
      return s[S.outcomeRentalEnded];
    case MachineStatus.trafficExhausted:
      return s[S.outcomeExhausted];
    case MachineStatus.canConnect:
    case MachineStatus.unknownState:
    case MachineStatus.notAMachine:
    case null:
      return s[S.unknownFact];
  }
}

/// What the panel can ask the home to do.
class SessionOutcomeActions {
  const SessionOutcomeActions({
    required this.onClose,
    required this.onRetry,
    required this.onBuy,
    required this.onTurnOff,
    required this.onUseUu,
    required this.onContactSupport,
    required this.onBackToList,
  });

  /// Hide the panel (the detail page is under it).
  final VoidCallback onClose;

  /// Connect again (the machine, or the device code).
  final VoidCallback onRetry;
  final VoidCallback onBuy;

  /// Switch acceleration off (with the usual confirmation).
  final VoidCallback onTurnOff;

  /// The detail page's "use another tool" block.
  final VoidCallback onUseUu;

  /// The portal's help page.
  final VoidCallback onContactSupport;
  final VoidCallback onBackToList;
}

/// What the outcome says and offers, laid out by [SessionOutcomePanel] (the
/// desktop) or the phone's sheet.
@immutable
class SessionOutcomeParts {
  const SessionOutcomeParts({
    required this.title,
    required this.subtitle,
    required this.body,
    required this.buttons,
    required this.links,
  });

  /// "Could not connect" or "The session ended".
  final String title;

  /// The machine's name and order number, or the device code.
  final String? subtitle;

  /// Why, and what can be done, as paragraphs.
  final List<Widget> body;

  /// The actions, the main one last.
  final List<Widget> buttons;

  /// Quieter text actions.
  final List<Widget> links;
}

/// The content of the outcome [o] for [entry] (see [SessionOutcomePanel]).
SessionOutcomeParts sessionOutcomeParts(
  BuildContext context, {
  required SessionOutcome o,
  required MachineEntry? entry,
  required bool canBuy,
  required SessionOutcomeActions actions,
  String Function(String id)? formatId,
}) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final title =
        o.hadConnected ? s[S.outcomeEndedTitle] : s[S.outcomeFailedTitle];
    final subtitle = o.isDeviceCode
        ? s.f(S.outcomeDeviceSubtitle,
            {'code': formatId?.call(o.peerId) ?? o.peerId})
        : (entry == null
            ? null
            : '${machineName(s, entry.order)} · '
                '${shortOrderNumber(entry.order.id)}');

    final body = <Widget>[];
    final buttons = <Widget>[];
    final links = <Widget>[];

    Widget para(String value, {Color? color, Key? key}) => Text(value,
        key: key, style: text.callout.copyWith(color: color ?? t.text));
    Widget secondary(String value) => para(value, color: t.textSecondary);

    MpButton button(String key, String label, VoidCallback onPressed,
            {ButtonKind kind = ButtonKind.secondary, MacPoolIconData? icon}) =>
        MpButton(
          key: ValueKey('macpool-outcome-$key'),
          kind: kind,
          label: label,
          icon: icon,
          minWidth: 88,
          onPressed: onPressed,
        );
    final close = button('close', s[S.close], actions.onClose);
    final retry = button('retry', s[S.retryNow], actions.onRetry,
        kind: ButtonKind.primary, icon: MacPoolIcons.refreshCw);
    final support = MpButton(
      key: const ValueKey('macpool-outcome-support'),
      kind: ButtonKind.text,
      label: s[S.outcomeContactSupport],
      semanticLabel: '${s[S.outcomeContactSupport]} (${s[S.opensInBrowser]})',
      trailingIcon: MacPoolIcons.arrowUpRight,
      onPressed: actions.onContactSupport,
    );

    Widget? details;
    if (o.upstreamText.isNotEmpty) {
      details = Container(
        key: const ValueKey('macpool-outcome-message'),
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        decoration: BoxDecoration(
          color: t.fill,
          borderRadius: BorderRadius.circular(MacPoolMetrics.radiusXs),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s[S.outcomeDetails],
                      style: text.caption.copyWith(color: t.textSecondary)),
                  const SizedBox(height: 2),
                  SelectableText(o.upstreamText,
                      style: text.mono(MacPoolMetrics.textFootnote,
                          color: t.text)),
                ],
              ),
            ),
            MpCopyButton(
              read: () => o.upstreamText,
              label: s.f(S.copyItem, {'item': s[S.outcomeDetails]}),
            ),
          ],
        ),
      );
    }

    final view = entry?.view;
    final hasUu = view != null &&
        view.otherTools != OtherTools.none &&
        entry!.order.usableAccess != null;

    void generic() {
      body.add(para(upstreamFailureText(s, o.failure),
          key: const ValueKey('macpool-outcome-upstream')));
      if (o.isDeviceCode &&
          (o.failure == UpstreamFailure.idNotFound ||
              o.failure == UpstreamFailure.offline)) {
        body.add(secondary(s[S.outcomeCodeCheck]));
      }
      if (o.failure != UpstreamFailure.wrongPassword) {
        body.add(secondary(s[S.outcomeGenericHint]));
        if (details != null) body.add(details);
        links.add(support);
      }
      buttons.addAll([close, retry]);
    }

    switch (o.reason) {
      case OutcomeReason.checking:
        body.add(Row(
          key: const ValueKey('macpool-outcome-checking'),
          children: [
            MpSpinner(size: 16, color: t.accent),
            const SizedBox(width: 8),
            Expanded(
                child: Text(s[S.outcomeChecking],
                    style: text.callout.copyWith(color: t.accent))),
          ],
        ));
        body.add(secondary(upstreamFailureText(s, o.failure)));
        buttons.add(close);
      case OutcomeReason.trafficExhausted:
        final none = (entry?.order.rdHub?.traffic?.totalBytes ?? 1) <= 0;
        body.add(para(none ? s[S.outcomeNoTraffic] : s[S.outcomeExhausted],
            key: const ValueKey('macpool-outcome-exhausted')));
        body.add(secondary(
            canBuy ? s[S.outcomeExhaustedBuy] : s[S.outcomeExhaustedNoBuy]));
        if (!canBuy) links.add(support);
        if (hasUu) {
          buttons.add(button('uu', s[S.outcomeUseUu], actions.onUseUu,
              kind: canBuy ? ButtonKind.secondary : ButtonKind.primary));
        }
        if (canBuy) {
          buttons.add(button('buy', s[S.buyTraffic], actions.onBuy,
              kind: ButtonKind.primary, icon: MacPoolIcons.shoppingBag));
        }
        if (buttons.isEmpty) buttons.add(close);
        final hub = entry?.order.rdHub;
        if (view != null &&
            view.showToggle &&
            view.toggleEnabled &&
            (hub?.on ?? false)) {
          links.insert(
              0,
              MpButton(
                key: const ValueKey('macpool-outcome-turn-off'),
                kind: ButtonKind.quiet,
                label: s[S.outcomeTurnOff],
                onPressed: actions.onTurnOff,
              ));
        }
      case OutcomeReason.registering:
        body.add(para(s[S.outcomeRegistering],
            key: const ValueKey('macpool-outcome-registering')));
        buttons.addAll([close, retry]);
      case OutcomeReason.orderBlocked:
        body.add(para(blockedText(s, entry, o.blockedStatus),
            key: const ValueKey('macpool-outcome-blocked')));
        buttons.add(button('details', s[S.viewDetails], actions.onClose,
            kind: ButtonKind.primary));
      case OutcomeReason.orderGone:
        body.add(para(s[S.orderGoneTitle],
            key: const ValueKey('macpool-outcome-gone')));
        body.add(secondary(s[S.orderGoneBody]));
        buttons.add(button('back', s[S.backToList], actions.onBackToList,
            kind: ButtonKind.primary, icon: MacPoolIcons.arrowLeft));
      case OutcomeReason.portalUnreachable:
        body.add(para(s[S.outcomeUnchecked],
            key: const ValueKey('macpool-outcome-unchecked')));
        body.add(secondary(upstreamFailureText(s, o.failure)));
        if (details != null) body.add(details);
        buttons.addAll([close, retry]);
      case OutcomeReason.wrongPassword:
        body.add(para(s[S.outcomeWrongPassword],
            key: const ValueKey('macpool-outcome-wrong-password')));
        body.add(secondary(s[S.outcomeWrongPasswordNext]));
        buttons.addAll([
          close,
          button('retry', s[S.outcomeConnectAgain], actions.onRetry,
              kind: ButtonKind.primary, icon: MacPoolIcons.monitorUp),
        ]);
      case OutcomeReason.upstream:
        generic();
    }
    return SessionOutcomeParts(
        title: title,
        subtitle: subtitle,
        body: body,
        buttons: buttons,
        links: links);
}

/// The panel: a veil over the window and a card with the outcome.
class SessionOutcomePanel extends StatelessWidget {
  const SessionOutcomePanel({
    super.key,
    required this.outcome,
    required this.entry,
    required this.canBuy,
    required this.actions,
    this.formatId,
  });

  final SessionOutcome outcome;

  /// The machine as the list has it now (null for a device code, or when
  /// it is not in the list).
  final MachineEntry? entry;

  /// [TrafficPurchaseController.offerFor] allows buying for the order.
  final bool canBuy;
  final SessionOutcomeActions actions;

  /// Formats a device code for display (RustDesk's own formatting).
  final String Function(String id)? formatId;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final o = outcome;
    final parts = sessionOutcomeParts(context,
        o: o,
        entry: entry,
        canBuy: canBuy,
        actions: actions,
        formatId: formatId);
    final title = parts.title;
    final subtitle = parts.subtitle;
    final body = parts.body;
    final buttons = parts.buttons;
    final links = parts.links;

    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: title,
      child: ColoredBox(
        color: t.overlay,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Container(
                key: ValueKey('macpool-outcome-reason-${o.reason.name}'),
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: t.raise,
                  borderRadius: BorderRadius.circular(MacPoolMetrics.radiusXl),
                  boxShadow: t.elevDialog,
                ),
                child: DefaultTextStyle(
                  style: text.callout,
                  child: Column(
                    key: const ValueKey('macpool-outcome'),
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Semantics(
                                    header: true,
                                    child: Text(title, style: text.title3)),
                                if (subtitle != null) ...[
                                  const SizedBox(height: 2),
                                  Text(subtitle,
                                      style: text.footnote
                                          .copyWith(color: t.textSecondary)),
                                ],
                              ],
                            ),
                          ),
                          MpIconButton(
                            key: const ValueKey('macpool-outcome-x'),
                            icon: MacPoolIcons.x,
                            label: s[S.close],
                            color: t.textSecondary,
                            onPressed: actions.onClose,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      for (var i = 0; i < body.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        body[i],
                      ],
                      const SizedBox(height: 24),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 16,
                        runSpacing: 12,
                        children: [
                          Wrap(
                            spacing: 16,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: links,
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: buttons,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
