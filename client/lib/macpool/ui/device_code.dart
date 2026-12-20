import 'package:flutter/material.dart'
    show InputDecoration, Material, MaterialType, TextField, showGeneralDialog;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'acceleration.dart' show MacPoolScopes;
import 'icons.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

// "Connect with a device code" (design B9): a small dialog for a RustDesk
// ID, opened from a quiet entry under the machine list. Only the ID is
// asked for here; RustDesk's own password box asks for the password in the
// session window. The design's recent devices and file transfer are not
// offered.

/// What the host provides for connecting with a device code.
class DeviceCodeEntry {
  const DeviceCodeEntry({
    required this.onConnect,
    this.inputFormatter,
    this.formatId,
  });

  /// Opens a session to [id]: digits only, checked by [checkDeviceCode].
  final void Function(String id) onConnect;

  /// Groups the digits while typing (the host passes RustDesk's own ID
  /// formatter). Null: no grouping.
  final TextInputFormatter? inputFormatter;

  /// Formats an ID for display (RustDesk's own). Null: as it is.
  final String Function(String id)? formatId;

  String format(String id) => formatId?.call(id) ?? id;
}

/// The text for a rejected device code.
String deviceCodeProblemText(MacPoolStrings s, DeviceCodeProblem p) =>
    switch (p) {
      DeviceCodeProblem.empty => s[S.codeEmpty],
      DeviceCodeProblem.notDigits => s[S.codeNotDigits],
      DeviceCodeProblem.tooShort => s[S.codeTooShort],
      DeviceCodeProblem.tooLong => s[S.codeTooLong],
    };

/// Shows the dialog; the accepted ID (without spaces), or null when
/// cancelled.
Future<String?> showDeviceCodeDialog(
    BuildContext context, DeviceCodeEntry entry) {
  final s = context.s;
  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: s[S.cancel],
    barrierColor: context.mp.overlay,
    transitionDuration: MacPoolMetrics.duration2,
    pageBuilder: (dialogContext, _, __) => MacPoolScopes.carry(
      from: context,
      child: DeviceCodeDialog(entry: entry),
    ),
    transitionBuilder: (context, animation, _, child) => FadeTransition(
      opacity: CurvedAnimation(
          parent: animation, curve: MacPoolMetrics.easeStandard),
      child: child,
    ),
  );
}

/// The dialog (`.dialog.codebox`). Pops the accepted ID.
class DeviceCodeDialog extends StatefulWidget {
  const DeviceCodeDialog({super.key, required this.entry, this.initial});

  final DeviceCodeEntry entry;

  /// Prefilled text (screenshots).
  final String? initial;

  @override
  State<DeviceCodeDialog> createState() => _DeviceCodeDialogState();
}

class _DeviceCodeDialogState extends State<DeviceCodeDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  final _focus = FocusNode();
  DeviceCodeProblem? _problem;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final check = checkDeviceCode(_controller.text);
    if (!check.ok) {
      setState(() => _problem = check.problem);
      _focus.requestFocus();
      return;
    }
    Navigator.of(context).pop(check.id);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final problem = _problem;
    final title = s[S.codeTitle];
    final field = Container(
      decoration: BoxDecoration(
        color: t.field,
        borderRadius: BorderRadius.circular(MacPoolMetrics.radiusSm),
        border: Border.all(
            color: problem == null ? t.lineStrong : t.danger, width: 1),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Material(
        type: MaterialType.transparency,
        child: TextField(
          key: const ValueKey('macpool-code-field'),
          controller: _controller,
          focusNode: _focus,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            if (widget.entry.inputFormatter != null)
              widget.entry.inputFormatter!,
          ],
          style: text.body.copyWith(
              color: t.text,
              fontFeatures: const [FontFeature.tabularFigures()]),
          cursorColor: t.accent,
          decoration: InputDecoration.collapsed(
            hintText: s[S.codeHint],
            hintStyle: text.body.copyWith(color: t.textTertiary),
          ),
          onChanged: (_) {
            if (_problem != null) setState(() => _problem = null);
          },
          onSubmitted: (_) => _submit(),
        ),
      ),
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: title,
            child: Container(
              key: const ValueKey('macpool-code-dialog'),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: t.raise,
                borderRadius: BorderRadius.circular(MacPoolMetrics.radiusXl),
                boxShadow: t.elevDialog,
              ),
              child: DefaultTextStyle(
                style: text.callout,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Semantics(
                              header: true,
                              child: Text(title, style: text.title3)),
                        ),
                        MpIconButton(
                          key: const ValueKey('macpool-code-close'),
                          icon: MacPoolIcons.x,
                          label: s[S.close],
                          color: t.textSecondary,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(s[S.codeIntro],
                        style: text.callout.copyWith(color: t.textSecondary)),
                    const SizedBox(height: 16),
                    Text(s[S.deviceCode],
                        style: text.footnote.copyWith(
                            color: t.text,
                            fontWeight: MacPoolMetrics.weightSemibold)),
                    const SizedBox(height: 6),
                    Semantics(
                      textField: true,
                      label: s[S.deviceCode],
                      child: field,
                    ),
                    if (problem != null) ...[
                      const SizedBox(height: 6),
                      Semantics(
                        liveRegion: true,
                        child: Text(deviceCodeProblemText(s, problem),
                            key: const ValueKey('macpool-code-problem'),
                            style: text.footnote.copyWith(color: t.danger)),
                      ),
                    ],
                    const SizedBox(height: 24),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        MpButton(
                          key: const ValueKey('macpool-code-cancel'),
                          kind: ButtonKind.secondary,
                          label: s[S.cancel],
                          minWidth: 88,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        MpButton(
                          key: const ValueKey('macpool-code-connect'),
                          label: s[S.connect],
                          icon: MacPoolIcons.monitorUp,
                          minWidth: 88,
                          onPressed: _submit,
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
    );
  }
}
