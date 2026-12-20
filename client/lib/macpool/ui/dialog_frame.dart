import 'package:flutter/material.dart' show Theme, showGeneralDialog;
import 'package:flutter/widgets.dart';

import 'layout.dart';
import 'strings.dart';
import 'theme.dart';

// The frame shared by the dialogs (`.dialog`): a raised card in the middle
// of the window on the desktop, a bottom sheet on a phone (the design's
// `.android .veil .dialog`). The dialogs live in the host's Navigator
// overlay, so the system back button closes them.

/// Carries this UI's theme, strings, fonts and layout into a route that is
/// built outside of it (dialogs, which live in the Navigator's overlay).
abstract final class MacPoolScopes {
  static Widget carry({required BuildContext from, required Widget child}) {
    final theme = Theme.of(from);
    final strings = MacPoolStrings.of(from);
    final fonts = MacPoolFontScope.of(from);
    final layout = MacPoolLayoutScope.of(from);
    final style = from.mpText.callout;
    return Theme(
      data: theme,
      child: MacPoolFontScope(
        fonts: fonts,
        child: MacPoolStringsScope(
          strings: strings,
          child: MacPoolLayoutScope(
            layout: layout,
            child: DefaultTextStyle(style: style, child: child),
          ),
        ),
      ),
    );
  }
}

/// Shows a dialog of this UI built by [builder]: faded in over the window,
/// or slid up from the bottom on a phone. Tapping outside cancels.
Future<T?> showMpDialog<T>(BuildContext context, WidgetBuilder builder) {
  final phone = context.mpLayout.phone;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: context.s[S.cancel],
    barrierColor: context.mp.overlay,
    transitionDuration: MacPoolMetrics.duration2,
    pageBuilder: (dialogContext, _, __) =>
        MacPoolScopes.carry(from: context, child: Builder(builder: builder)),
    transitionBuilder: (context, animation, _, child) {
      final curved =
          CurvedAnimation(parent: animation, curve: MacPoolMetrics.easeStandard);
      if (!phone) return FadeTransition(opacity: curved, child: child);
      return SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero)
            .animate(curved),
        child: child,
      );
    },
  );
}

/// The surface of a dialog: a card of at most [maxWidth] in the middle, or a
/// bottom sheet with a grab handle on a phone. [label] names the route for
/// screen readers; [surfaceKey] goes on the card.
class MpDialogSurface extends StatelessWidget {
  const MpDialogSurface({
    super.key,
    required this.label,
    required this.child,
    this.maxWidth = 480,
    this.surfaceKey,
  });

  final String label;
  final Widget child;
  final double maxWidth;
  final Key? surfaceKey;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    if (!context.mpLayout.phone) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: label,
              child: Container(
                key: surfaceKey,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: t.raise,
                  borderRadius: BorderRadius.circular(MacPoolMetrics.radiusXl),
                  boxShadow: t.elevDialog,
                ),
                child: child,
              ),
            ),
          ),
        ),
      );
    }
    return MpSheet(label: label, surfaceKey: surfaceKey, child: child);
  }
}

/// A bottom sheet (`.android .veil .dialog`): full width, rounded at the
/// top, a grab handle, at most 94 % of the screen high, clear of the
/// gesture bar and of display cut-outs at the sides. [child] is laid out
/// with a bounded height: let it scroll.
class MpSheet extends StatelessWidget {
  const MpSheet({
    super.key,
    required this.label,
    required this.child,
    this.surfaceKey,
  });

  final String label;
  final Widget child;
  final Key? surfaceKey;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final media = MediaQuery.of(context);
    final safe = media.padding;
    final keyboard = media.viewInsets.bottom;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 640,
            maxHeight:
                (media.size.height - keyboard - safe.top) * 0.94,
          ),
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: label,
            child: Container(
              key: surfaceKey,
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(20 + safe.left, 8,
                  20 + safe.right, 24 + (keyboard > 0 ? 0 : safe.bottom)),
              decoration: BoxDecoration(
                color: t.raise,
                borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(MacPoolMetrics.radiusXl)),
                boxShadow: t.elevDialog,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: t.line,
                        borderRadius:
                            BorderRadius.circular(MacPoolMetrics.radiusFull),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Flexible(child: child),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The buttons at the foot of a dialog: at the end of the row on the
/// desktop, sharing the width on a phone (`.android .dialog .actions`).
class MpDialogActions extends StatelessWidget {
  const MpDialogActions({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (!context.mpLayout.phone) {
      return Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        runSpacing: 8,
        children: children,
      );
    }
    return Row(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: children[i]),
        ],
      ],
    );
  }
}
