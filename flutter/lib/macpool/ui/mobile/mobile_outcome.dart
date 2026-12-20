import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import '../dialog_frame.dart';
import '../icons.dart';
import '../session_outcome.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets.dart';

// "Could not connect" / "the session ended" on a phone (design D7): a sheet
// from the bottom over the machine's detail page, with the same content as
// the desktop's panel (sessionOutcomeParts).

class SessionOutcomeSheet extends StatelessWidget {
  const SessionOutcomeSheet({
    super.key,
    required this.outcome,
    required this.entry,
    required this.canBuy,
    required this.actions,
    this.formatId,
  });

  final SessionOutcome outcome;
  final MachineEntry? entry;
  final bool canBuy;
  final SessionOutcomeActions actions;
  final String Function(String id)? formatId;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final parts = sessionOutcomeParts(context,
        o: outcome,
        entry: entry,
        canBuy: canBuy,
        actions: actions,
        formatId: formatId);
    final buttons = parts.buttons;
    final content = DefaultTextStyle(
      style: text.callout,
      child: SingleChildScrollView(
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
                          child: Text(parts.title, style: text.title3)),
                      if (parts.subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(parts.subtitle!,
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
            const SizedBox(height: 12),
            for (var i = 0; i < parts.body.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              parts.body[i],
            ],
            const SizedBox(height: 24),
            // Two buttons share the row, the main one on the right as in
            // the dialogs; more go one under the other.
            if (buttons.length <= 2)
              MpDialogActions(children: buttons)
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < buttons.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    buttons[i],
                  ],
                ],
              ),
            if (parts.links.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                children: parts.links,
              ),
            ],
          ],
        ),
      ),
    );
    return Stack(
      key: ValueKey('macpool-outcome-sheet-${outcome.serial}'),
      children: [
        // The veil: a tap outside closes the sheet.
        Positioned.fill(
          child: GestureDetector(
            key: const ValueKey('macpool-outcome-veil'),
            behavior: HitTestBehavior.opaque,
            onTap: actions.onClose,
            child: ColoredBox(color: t.overlay),
          ),
        ),
        Positioned.fill(
          child: MpSheet(
            label: parts.title,
            surfaceKey: ValueKey('macpool-outcome-reason-${outcome.reason.name}'),
            child: content,
          ),
        ),
      ],
    );
  }
}
