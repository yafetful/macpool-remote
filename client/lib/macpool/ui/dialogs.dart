import 'package:flutter/widgets.dart';

import 'acceleration.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

// Small dialogs (`.dialog`): the sign-out confirmation and the third-party
// notices. They live in the host's Navigator overlay.

/// The frame of a dialog: a raised card with a title, content and actions.
class MpDialog extends StatelessWidget {
  const MpDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
    this.maxWidth = 480,
    this.scrollable = true,
  });

  final String title;
  final Widget content;
  final List<Widget> actions;
  final double maxWidth;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final text = context.mpText;
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text(title, style: text.title3)),
        const SizedBox(height: 16),
        if (scrollable)
          Flexible(child: SingleChildScrollView(child: content))
        else
          content,
        const SizedBox(height: 24),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: actions,
        ),
      ],
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: title,
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: t.raise,
                borderRadius: BorderRadius.circular(MacPoolMetrics.radiusXl),
                boxShadow: t.elevDialog,
              ),
              child: DefaultTextStyle(style: text.callout, child: body),
            ),
          ),
        ),
      ),
    );
  }
}

Future<T?> _show<T>(BuildContext context, WidgetBuilder builder) =>
    showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: context.s[S.cancel],
      barrierColor: context.mp.overlay,
      transitionDuration: MacPoolMetrics.duration2,
      pageBuilder: (dialogContext, _, __) =>
          MacPoolScopes.carry(from: context, child: Builder(builder: builder)),
      transitionBuilder: (context, animation, _, child) => FadeTransition(
        opacity: CurvedAnimation(
            parent: animation, curve: MacPoolMetrics.easeStandard),
        child: child,
      ),
    );

/// "Sign out?": true when confirmed.
Future<bool> showSignOutDialog(BuildContext context) async {
  final s = context.s;
  final r = await _show<bool>(
    context,
    (context) => MpDialog(
      key: const ValueKey('macpool-sign-out-dialog'),
      title: s[S.signOutTitle],
      content: Text(s[S.signOutBody],
          style: context.mpText.callout
              .copyWith(color: context.mp.textSecondary)),
      actions: [
        MpButton(
          key: const ValueKey('macpool-sign-out-cancel'),
          kind: ButtonKind.secondary,
          label: s[S.cancel],
          minWidth: 88,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        MpButton(
          key: const ValueKey('macpool-sign-out-confirm'),
          kind: ButtonKind.destructive,
          label: s[S.signOut],
          minWidth: 88,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Shows [notices] (plain text) in a scrollable dialog.
Future<void> showNoticesDialog(
    BuildContext context, String title, String notices) {
  final s = context.s;
  return _show<void>(
    context,
    (context) => MpDialog(
      key: const ValueKey('macpool-notices-dialog'),
      title: title,
      maxWidth: 640,
      content: Text(notices,
          style: context.mpText.mono(MacPoolMetrics.textCaption,
              color: context.mp.textSecondary)),
      actions: [
        MpButton(
          key: const ValueKey('macpool-notices-close'),
          kind: ButtonKind.secondary,
          label: s[S.close],
          minWidth: 88,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );
}
