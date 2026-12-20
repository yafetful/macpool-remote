import 'package:flutter/material.dart'
    show InputDecoration, Material, MaterialType, TextField;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'dialog_frame.dart';
import 'icons.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

// "Connect with a device code" (design B9): a small dialog for a RustDesk
// ID, opened from a quiet entry under the machine list. Only the ID is
// asked for here; RustDesk's own password box asks for the password in the
// session window. The design's recent devices and file transfer are not
// offered. On a phone the same form is a page of its own (asPage).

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
  return showMpDialog<String>(
      context, (context) => DeviceCodeDialog(entry: entry));
}

/// The dialog (`.dialog.codebox`). Pops the accepted ID, or, with
/// [onResult], hands it there.
class DeviceCodeDialog extends StatefulWidget {
  const DeviceCodeDialog({
    super.key,
    required this.entry,
    this.initial,
    this.asPage = false,
    this.onResult,
  });

  final DeviceCodeEntry entry;

  /// Prefilled text (screenshots).
  final String? initial;

  /// Laid out as the body of a page (a phone): no card, no close button,
  /// no cancel (the page's back does that), the button across the width.
  final bool asPage;

  /// Receives the accepted ID (null: cancelled). Null: the dialog's route
  /// is popped with it.
  final ValueChanged<String?>? onResult;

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

  void _finish(String? id) {
    final done = widget.onResult;
    if (done != null) {
      done(id);
    } else {
      Navigator.of(context).pop(id);
    }
  }

  void _submit() {
    final check = checkDeviceCode(_controller.text);
    if (!check.ok) {
      setState(() => _problem = check.problem);
      _focus.requestFocus();
      return;
    }
    _finish(check.id);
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
    final form = <Widget>[
      Text(s[S.codeIntro],
          style: text.callout.copyWith(color: t.textSecondary)),
      const SizedBox(height: 16),
      Text(s[S.deviceCode],
          style: text.footnote.copyWith(
              color: t.text, fontWeight: MacPoolMetrics.weightSemibold)),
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
    ];
    final connect = MpButton(
      key: const ValueKey('macpool-code-connect'),
      label: s[S.connect],
      icon: MacPoolIcons.monitorUp,
      minWidth: 88,
      size: widget.asPage ? ButtonSize.large : ButtonSize.normal,
      expand: widget.asPage,
      onPressed: _submit,
    );
    if (widget.asPage) {
      return Column(
        key: const ValueKey('macpool-code-page'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [...form, connect],
      );
    }
    return MpDialogSurface(
      label: title,
      maxWidth: 440,
      surfaceKey: const ValueKey('macpool-code-dialog'),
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
                      header: true, child: Text(title, style: text.title3)),
                ),
                MpIconButton(
                  key: const ValueKey('macpool-code-close'),
                  icon: MacPoolIcons.x,
                  label: s[S.close],
                  color: t.textSecondary,
                  onPressed: () => _finish(null),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ...form,
            MpDialogActions(
              children: [
                MpButton(
                  key: const ValueKey('macpool-code-cancel'),
                  kind: ButtonKind.secondary,
                  label: s[S.cancel],
                  minWidth: 88,
                  onPressed: () => _finish(null),
                ),
                connect,
              ],
            ),
          ],
        ),
      ),
    );
  }
}
