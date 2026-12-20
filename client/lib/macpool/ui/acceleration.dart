import 'package:flutter/material.dart' show Theme, showGeneralDialog;
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'format.dart';
import 'icons.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

// Switching acceleration (design B3): the confirmation before the switch,
// and the texts for its progress and failures shared by the card and the
// detail page.

/// What the confirmation says about traffic. Chosen from the order's
/// `rd_hub` only (see [accelerationConfirmOf]).
enum AccelerationConfirmKind {
  /// Turning on, the first switch-on gives `gift_gb` GB.
  onGift,

  /// Turning on, traffic is left from before; nothing new is given.
  onRemaining,

  /// Turning on, no gift and nothing left: a pack must be bought first.
  onNoTraffic,

  /// As [onNoTraffic], but nothing can be bought now.
  onNoTrafficCannotBuy,

  /// Turning on where traffic is not metered (`gift_gb` and `traffic` both
  /// null).
  onUnmetered,

  /// Turning off.
  off,

  /// Turning off while the traffic is used up (or was never given): the way
  /// out to the other tools.
  offExhausted,
}

/// The confirmation for switching [order]'s acceleration to [on].
///
/// [canBuy]: a pack could be bought after switching on (see
/// [canBuyTrafficFor]). `packs` cannot tell: it is empty whenever
/// acceleration is off.
AccelerationConfirmKind accelerationConfirmOf(Order order,
    {required bool on, required bool canBuy}) {
  final hub = order.rdHub;
  final traffic = hub?.traffic;
  if (!on) {
    final usedUp = traffic != null &&
        (traffic.exhausted ||
            traffic.totalBytes <= 0 ||
            traffic.remainingBytes <= 0);
    return usedUp
        ? AccelerationConfirmKind.offExhausted
        : AccelerationConfirmKind.off;
  }
  final gift = hub?.giftGb;
  if (gift != null && gift > 0) return AccelerationConfirmKind.onGift;
  if (traffic != null && !traffic.exhausted && traffic.remainingBytes > 0) {
    return AccelerationConfirmKind.onRemaining;
  }
  if (traffic == null && gift == null) {
    return AccelerationConfirmKind.onUnmetered;
  }
  return canBuy
      ? AccelerationConfirmKind.onNoTraffic
      : AccelerationConfirmKind.onNoTrafficCannotBuy;
}

/// Whether a traffic pack for [entry] could be bought after switching
/// acceleration on, as far as the client can tell before switching
/// (document section 7.3, note 4): packs are on sale at this site
/// (`rd_hub.packs_on_sale` not empty), payment methods exist
/// (`ordering_open`), and the order is not in its grace period (the portal
/// refuses packs then: `order_in_grace`). When the portal did not send
/// `packs_on_sale` (an older portal), only the last two are checked.
bool canBuyTrafficFor(MachinesController machines, MachineEntry entry) =>
    (entry.order.rdHub?.packsOnSale?.isNotEmpty ?? true) &&
    machines.paymentMethodsForEntry(entry).isNotEmpty &&
    entry.order.state != OrderState.grace;

/// The cheapest pack of `rd_hub.packs_on_sale`, for "packs start at ...";
/// null when the portal sent none (or no currency).
RdPack? cheapestPackOnSale(Order order) {
  final hub = order.rdHub;
  final onSale = hub?.packsOnSale;
  if (hub?.currency == null || onSale == null || onSale.isEmpty) return null;
  return onSale.reduce((a, b) => b.cents < a.cents ? b : a);
}

/// Text for a failed switch.
String accelerationErrorText(MacPoolStrings s, AccelerationError? e) =>
    switch (e) {
      AccelerationError.alreadyOn => s[S.accelErrorAlreadyOn],
      AccelerationError.notOn => s[S.accelErrorNotOn],
      AccelerationError.unavailable => s[S.accelErrorUnavailable],
      AccelerationError.machineNotInService => s[S.accelErrorNotInService],
      AccelerationError.orderOnHold => s[S.accelErrorOnHold],
      AccelerationError.orderEnding => s[S.accelErrorEnding],
      AccelerationError.orderMoving => s[S.accelErrorMoving],
      AccelerationError.accountSuspended => s[S.accelErrorSuspended],
      AccelerationError.noSuchOrder => s[S.accelErrorNoSuchOrder],
      AccelerationError.network => s[S.accelErrorNetwork],
      AccelerationError.serviceUnavailable => s[S.accelErrorService],
      _ => s[S.accelErrorOther],
    };

/// Why the switch is greyed out (`rd_hub.refusal`).
String refusalText(MacPoolStrings s, RdHubRefusal? r) => switch (r) {
      RdHubRefusal.rdHubUnavailable => s[S.accelErrorUnavailable],
      RdHubRefusal.machineNotInService => s[S.accelErrorNotInService],
      RdHubRefusal.orderOnHold => s[S.accelErrorOnHold],
      RdHubRefusal.orderEnding => s[S.accelErrorEnding],
      RdHubRefusal.orderMoving => s[S.accelErrorMoving],
      _ => s[S.accelUnavailableNow],
    };

/// Shows the confirmation; true when the customer confirmed. Needs a
/// Navigator above [context]; the dialog takes this UI's theme, strings and
/// fonts from [context].
Future<bool> showAccelerationDialog(
  BuildContext context, {
  required Order order,
  required bool on,
  required bool canBuy,
}) async {
  final kind = accelerationConfirmOf(order, on: on, canBuy: canBuy);
  final s = context.s;
  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: s[S.cancel],
    barrierColor: context.mp.overlay,
    transitionDuration: MacPoolMetrics.duration2,
    pageBuilder: (dialogContext, _, __) => MacPoolScopes.carry(
      from: context,
      child: AccelerationDialog(order: order, on: on, kind: kind),
    ),
    transitionBuilder: (context, animation, _, child) => FadeTransition(
      opacity: CurvedAnimation(
          parent: animation, curve: MacPoolMetrics.easeStandard),
      child: child,
    ),
  );
  return result ?? false;
}

/// The confirmation dialog (`.dialog`). Pops `true` on confirm.
class AccelerationDialog extends StatelessWidget {
  const AccelerationDialog({
    super.key,
    required this.order,
    required this.on,
    required this.kind,
  });

  final Order order;
  final bool on;
  final AccelerationConfirmKind kind;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final traffic = order.rdHub?.traffic;

    final String title;
    final points = <String>[];
    (Tone, String)? note;
    switch (kind) {
      case AccelerationConfirmKind.onGift:
      case AccelerationConfirmKind.onRemaining:
      case AccelerationConfirmKind.onNoTraffic:
      case AccelerationConfirmKind.onNoTrafficCannotBuy:
      case AccelerationConfirmKind.onUnmetered:
        title = s[S.dlgOnTitle];
        points.addAll([s[S.dlgRestart], s[S.dlgOnUseMpr], s[S.dlgTiming]]);
        note = switch (kind) {
          AccelerationConfirmKind.onGift => (
              Tone.info,
              s.f(S.dlgGift, {'gb': order.rdHub?.giftGb ?? 0})
            ),
          AccelerationConfirmKind.onRemaining => (
              Tone.info,
              s.f(S.dlgRemaining,
                  {'remaining': formatBytes(traffic?.remainingBytes ?? 0)})
            ),
          AccelerationConfirmKind.onNoTraffic => (
              Tone.warning,
              switch (cheapestPackOnSale(order)) {
                final RdPack p => s.f(S.dlgNoTrafficFrom, {
                    'price': formatMoney(p.cents, order.rdHub!.currency!)
                  }),
                null => s[S.dlgNoTraffic],
              }
            ),
          AccelerationConfirmKind.onNoTrafficCannotBuy => (
              Tone.warning,
              s[S.dlgNoTrafficNoBuy]
            ),
          _ => (Tone.info, s[S.unmetered]),
        };
      case AccelerationConfirmKind.off:
        title = s[S.dlgOffTitle];
        points.addAll([s[S.dlgRestart], s[S.dlgOffNoMpr]]);
        if (traffic != null) note = (Tone.info, s[S.dlgOffKept]);
      case AccelerationConfirmKind.offExhausted:
        title = s[S.dlgOffExhaustedTitle];
        points.addAll([
          (traffic?.totalBytes ?? 0) > 0
              ? s[S.dlgOffExhaustedLead]
              : s[S.dlgOffNoTrafficLead],
          s[S.dlgRestart],
        ]);
        note = (Tone.info, s[S.dlgOffKept]);
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: title,
            child: Container(
              key: const ValueKey('macpool-accel-dialog'),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: t.raise,
                borderRadius: BorderRadius.circular(MacPoolMetrics.radiusXl),
                boxShadow: t.elevDialog,
              ),
              child: DefaultTextStyle(
                style: text.callout,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                          header: true,
                          child: Text(title, style: text.title3)),
                      const SizedBox(height: 16),
                      KeyedSubtree(
                        key: ValueKey('macpool-accel-variant-${kind.name}'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            MpPoints(points: points),
                            if (note != null) ...[
                              const SizedBox(height: 16),
                              MpNote(
                                tone: note.$1,
                                icon: note.$1 == Tone.warning
                                    ? MacPoolIcons.triangleAlert
                                    : MacPoolIcons.info,
                                child: Text(note.$2),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          MpButton(
                            key: const ValueKey('macpool-accel-cancel'),
                            kind: ButtonKind.secondary,
                            label: s[S.cancel],
                            minWidth: 88,
                            onPressed: () =>
                                Navigator.of(context).pop(false),
                          ),
                          MpButton(
                            key: const ValueKey('macpool-accel-confirm'),
                            label: on ? s[S.dlgConfirmOn] : s[S.dlgConfirmOff],
                            minWidth: 88,
                            onPressed: () => Navigator.of(context).pop(true),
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

/// Carries this UI's theme, strings and fonts into a route that is built
/// outside of it (dialogs, which live in the Navigator's overlay).
abstract final class MacPoolScopes {
  static Widget carry({required BuildContext from, required Widget child}) {
    final theme = Theme.of(from);
    final strings = MacPoolStrings.of(from);
    final fonts = MacPoolFontScope.of(from);
    final style = from.mpText.callout;
    return Theme(
      data: theme,
      child: MacPoolFontScope(
        fonts: fonts,
        child: MacPoolStringsScope(
          strings: strings,
          child: DefaultTextStyle(style: style, child: child),
        ),
      ),
    );
  }
}
