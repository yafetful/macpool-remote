import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import '../icons.dart';
import '../machine_card.dart';
import '../strings.dart';
import '../traffic_purchase.dart';
import '../widgets.dart';
import 'mobile_frame.dart';

// The action bar at the foot of a machine's detail page on a phone (design
// D3's `.stickyactions`): the machine's main action, as on its card
// (machineActionsOf), within thumb's reach.

class MobileMachineActionBar extends StatelessWidget {
  const MobileMachineActionBar({
    super.key,
    required this.orderId,
    required this.machines,
    required this.purchases,
    required this.onConnect,
    required this.onBuy,
    required this.onOtherTools,
    this.padBottom = true,
  });

  final String orderId;
  final MachinesController machines;
  final TrafficPurchaseController purchases;
  final void Function(Order order) onConnect;
  final void Function(Order order) onBuy;

  /// "Use another tool": the page scrolls to that block.
  final VoidCallback onOtherTools;
  final bool padBottom;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([machines, purchases]),
      builder: (context, _) {
        final s = context.s;
        final entry = machines.entry(orderId);
        if (entry == null) {
          return MobileActionBar(padBottom: padBottom, children: const []);
        }
        final order = entry.order;
        final actions = machineActionsOf(
            entry, buyEntryOf(purchases.offerFor(orderId), entry));
        final Widget? primary = switch (actions.primary) {
          MachinePrimaryAction.connect ||
          MachinePrimaryAction.connectDisabled =>
            MpButton(
              key: const ValueKey('macpool-detail-connect'),
              label: s[S.connect],
              icon: MacPoolIcons.monitorUp,
              expand: true,
              onPressed: actions.primary == MachinePrimaryAction.connect
                  ? () => onConnect(order)
                  : null,
            ),
          MachinePrimaryAction.buy => MpButton(
              key: const ValueKey('macpool-detail-bar-buy'),
              label: s[S.buyTraffic],
              icon: MacPoolIcons.shoppingBag,
              expand: true,
              onPressed: () => onBuy(order),
            ),
          MachinePrimaryAction.otherTool => MpButton(
              key: const ValueKey('macpool-detail-bar-other'),
              kind: ButtonKind.soft,
              label: s[S.useOtherTool],
              trailingIcon: MacPoolIcons.arrowRight,
              expand: true,
              onPressed: onOtherTools,
            ),
          MachinePrimaryAction.none => null,
        };
        return MobileActionBar(
          padBottom: padBottom,
          children: [
            if (actions.otherToolLink) ...[
              MpButton(
                key: const ValueKey('macpool-detail-bar-other'),
                kind: ButtonKind.text,
                label: s[S.useOtherTool],
                onPressed: onOtherTools,
              ),
              const SizedBox(width: 12),
            ],
            if (primary != null) Expanded(child: primary),
          ],
        );
      },
    );
  }
}
