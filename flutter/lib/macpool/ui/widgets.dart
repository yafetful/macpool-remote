import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' show Tooltip, TooltipTriggerMode;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'icons.dart';
import 'layout.dart';
import 'strings.dart';
import 'theme.dart';

// The design's small components: buttons, badges, meter, notes, switch,
// spinner. Plain widgets (no Material ink), so they look the same inside
// any host app.

/// The colour families of the design (`.success`, `.warning`, ...).
enum Tone { success, warning, danger, info, neutral }

extension ToneColors on Tone {
  Color ink(MacPoolTokens t) => switch (this) {
        Tone.success => t.success,
        Tone.warning => t.warning,
        Tone.danger => t.danger,
        Tone.info => t.info,
        Tone.neutral => t.textSecondary,
      };

  Color tint(MacPoolTokens t) => switch (this) {
        Tone.success => t.successSoft,
        Tone.warning => t.warningSoft,
        Tone.danger => t.dangerSoft,
        Tone.info => t.infoSoft,
        Tone.neutral => t.fill,
      };
}

enum ButtonKind {
  /// Filled with the accent.
  primary,

  /// Grey fill.
  secondary,

  /// Accent tint with a thin accent edge.
  soft,

  /// A text link in the accent colour.
  text,

  /// A text link in the secondary text colour.
  quiet,

  /// Danger tint with danger text (`.btn.weak`): sign out.
  weak,

  /// Filled with the danger colour (`.btn.destructive`): confirm a
  /// destructive action.
  destructive,
}

enum ButtonSize { small, normal, large }

/// Tracks hover and press; the base of the buttons of this UI.
class MpPressable extends StatefulWidget {
  const MpPressable({
    super.key,
    required this.onTap,
    required this.builder,
    this.semanticLabel,
    this.tooltip,
  });

  final VoidCallback? onTap;
  final Widget Function(BuildContext context, bool hover, bool pressed)
      builder;
  final String? semanticLabel;
  final String? tooltip;

  @override
  State<MpPressable> createState() => MpPressableState();
}

class MpPressableState extends State<MpPressable> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    Widget child = widget.builder(context, enabled && _hover, _pressed);
    child = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        child: child,
      ),
    );
    child = Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: child,
    );
    final tip = widget.tooltip;
    if (tip != null) {
      child = _Tooltip(message: tip, child: child);
    }
    return child;
  }
}

/// A tooltip that works without a Material ancestor when there is none.
class _Tooltip extends StatelessWidget {
  const _Tooltip({required this.message, required this.child});

  final String message;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // On touch screens there is no hover: the tip opens on a long press,
    // where the host provides an Overlay.
    if (context.mpLayout.touch && Overlay.maybeOf(context) != null) {
      return Tooltip(
        message: message,
        triggerMode: TooltipTriggerMode.longPress,
        child: child,
      );
    }
    // Only a semantic hint: a hover tooltip needs an Overlay, which the
    // host app provides; keep this widget usable without one.
    return Semantics(tooltip: message, child: child);
  }
}

/// `.btn`, `.text`: a rounded button or a text link.
class MpButton extends StatelessWidget {
  const MpButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.kind = ButtonKind.primary,
    this.size = ButtonSize.normal,
    this.icon,
    this.trailingIcon,
    this.busy = false,
    this.minWidth,
    this.semanticLabel,
    this.tooltip,
    this.expand = false,
    this.strongText = false,
    this.danger = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final ButtonKind kind;

  /// Semibold text links (`.authbox .text`).
  final bool strongText;
  final ButtonSize size;
  final MacPoolIconData? icon;
  final MacPoolIconData? trailingIcon;

  /// Shows a spinner in place of [icon]; the button is not tappable.
  final bool busy;
  final double? minWidth;
  final String? semanticLabel;
  final String? tooltip;

  /// Fill the available width.
  final bool expand;

  /// Text links only: the danger colour (destructive actions).
  final bool danger;

  bool get _isText => kind == ButtonKind.text || kind == ButtonKind.quiet;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final text = context.mpText;
    final layout = context.mpLayout;
    final enabled = onPressed != null && !busy;
    return MpPressable(
      onTap: enabled ? onPressed : null,
      semanticLabel: semanticLabel,
      tooltip: tooltip,
      builder: (context, hover, pressed) {
        var (double height, double hPad, double fontSize) = switch (size) {
          ButtonSize.small => (32.0, 12.0, MacPoolMetrics.textFootnote),
          ButtonSize.normal => (
              _isText ? 32.0 : 36.0,
              16.0,
              _isText
                  ? MacPoolMetrics.textFootnote
                  : MacPoolMetrics.textCallout
            ),
          ButtonSize.large => (44.0, 16.0, MacPoolMetrics.textBody),
        };
        // Touch screens: 44 x 44 at least; text links in 14px on a phone
        // (the design's `.android .btn`, `.android .text`).
        height = math.max(height, layout.minTarget);
        if (layout.phone && _isText && size == ButtonSize.normal) {
          fontSize = MacPoolMetrics.textCallout;
        }
        Color fg;
        Color? bg;
        Color? edge;
        if (_isText) {
          fg = kind == ButtonKind.quiet && !hover ? t.textSecondary : t.accent;
          if (danger) fg = t.danger;
          if (!enabled) fg = t.textTertiary;
        } else if (!enabled) {
          bg = t.fill;
          fg = t.textTertiary;
        } else {
          switch (kind) {
            case ButtonKind.primary:
              bg = pressed
                  ? t.accentActive
                  : hover
                      ? t.accentHover
                      : t.accentFill;
              fg = t.onAccent;
            case ButtonKind.secondary:
              bg = hover || pressed ? t.fillStrong : t.fill;
              fg = t.text;
            case ButtonKind.soft:
              bg = t.accentSoft;
              fg = t.accent;
              edge = hover || pressed ? t.accent : t.softEdge;
            case ButtonKind.weak:
              bg = t.dangerSoft;
              fg = t.danger;
              edge = hover || pressed ? t.danger : null;
            case ButtonKind.destructive:
              bg = hover || pressed ? t.dangerFillHover : t.dangerFill;
              fg = t.onAccent;
            case ButtonKind.text:
            case ButtonKind.quiet:
              fg = t.accent;
          }
        }
        final style = text.button.copyWith(
          fontSize: fontSize,
          color: fg,
          fontWeight: _isText && !strongText
              ? MacPoolMetrics.weightNormal
              : MacPoolMetrics.weightSemibold,
          decoration: _isText && hover ? TextDecoration.underline : null,
          decorationColor: fg,
        );
        final iconSize = size == ButtonSize.large ? 18.0 : 16.0;
        final gap = _isText ? 4.0 : 8.0;
        final children = <Widget>[
          if (busy)
            MpSpinner(size: iconSize, color: fg)
          else if (icon != null)
            MacPoolIcon(icon!, size: iconSize, color: fg),
          if (busy || icon != null) SizedBox(width: gap),
          Flexible(
            child: Text(label,
                style: style,
                // A phone: a long label at a large text size takes a
                // second line rather than being cut off.
                maxLines: layout.phone ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center),
          ),
          if (trailingIcon != null) ...[
            SizedBox(width: gap),
            MacPoolIcon(trailingIcon!, size: iconSize, color: fg),
          ],
        ];
        Widget content = Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: children,
        );
        content = AnimatedContainer(
          duration: MacPoolMetrics.duration1,
          constraints: BoxConstraints(
              minHeight: height,
              minWidth: math.max(minWidth ?? 0, layout.minTarget)),
          padding: EdgeInsets.symmetric(horizontal: _isText ? 0 : hPad),
          decoration: _isText
              ? null
              : BoxDecoration(
                  color: bg,
                  borderRadius:
                      BorderRadius.circular(MacPoolMetrics.radiusFull),
                  border: edge == null ? null : Border.all(color: edge),
                ),
          // Centred, but only as large as the content (or the minimums).
          child: Align(widthFactor: 1, heightFactor: 1, child: content),
        );
        if (pressed && !_isText) {
          content = Transform.scale(scale: 0.97, child: content);
        }
        return content;
      },
    );
  }
}

/// `.ib`: a round icon button.
class MpIconButton extends StatelessWidget {
  const MpIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.label,
    this.size = 32,
    this.iconSize = 16,
    this.color,
    this.filled = false,
    this.busy = false,
  });

  final MacPoolIconData icon;
  final VoidCallback? onPressed;

  /// Accessible name (the icon has no text).
  final String label;
  final double size;
  final double iconSize;
  final Color? color;

  /// Grey fill (`.ib.more`).
  final bool filled;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    // Touch screens: 44 x 44 at least.
    final size = math.max(this.size, context.mpLayout.minTarget);
    return MpPressable(
      onTap: busy ? null : onPressed,
      semanticLabel: label,
      tooltip: label,
      builder: (context, hover, pressed) {
        final enabled = onPressed != null && !busy;
        final fg = !enabled
            ? t.textTertiary
            : hover
                ? t.accent
                : (color ?? t.textSecondary);
        final bg = filled
            ? (hover ? t.fillStrong : t.fill)
            : (hover ? t.hover : null);
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: busy
              ? MpSpinner(size: iconSize, color: fg)
              : MacPoolIcon(icon, size: iconSize, color: fg),
        );
      },
    );
  }
}

/// `.badge`: a pill with a dot.
class MpBadge extends StatelessWidget {
  const MpBadge(
      {super.key, required this.label, required this.tone, this.wrap = false});

  final String label;
  final Tone tone;

  /// The label may wrap onto a second line; the badge must then be given a
  /// bounded width.
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final ink = tone.ink(t);
    return Container(
      constraints: const BoxConstraints(minHeight: 24),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: tone.tint(t),
        borderRadius: BorderRadius.circular(MacPoolMetrics.radiusFull),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MpDot(color: ink),
          const SizedBox(width: 8),
          _expandIf(
            wrap,
            Text(label,
                maxLines: wrap ? 2 : 1,
                style: context.mpText.caption.copyWith(
                    color: ink,
                    height: 1.35,
                    fontWeight: MacPoolMetrics.weightSemibold)),
            flexible: true,
          ),
        ],
      ),
    );
  }
}

/// `.dot`: a 6px dot.
class MpDot extends StatelessWidget {
  const MpDot({super.key, required this.color, this.size = 6});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
}

/// `.meter`: a 4px progress bar. [fraction] is clamped to 0..1.
class MpMeter extends StatelessWidget {
  const MpMeter(
      {super.key,
      required this.fraction,
      this.tone,
      this.semanticLabel,
      this.height = 4});

  final double fraction;

  /// 4px in cards, 8px for the traffic of the detail page (`.quota`).
  final double height;

  /// Null: the accent colour.
  final Tone? tone;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final f = fraction.isNaN ? 0.0 : fraction.clamp(0.0, 1.0);
    return Semantics(
      label: semanticLabel,
      value: '${(f * 100).round()}%',
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: t.fill,
          borderRadius: BorderRadius.circular(MacPoolMetrics.radiusFull),
        ),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: f,
          heightFactor: 1,
          child: Container(
            decoration: BoxDecoration(
              color: tone?.ink(t) ?? t.accent,
              borderRadius: BorderRadius.circular(MacPoolMetrics.radiusFull),
            ),
          ),
        ),
      ),
    );
  }
}

/// `.note`: a tinted message strip with an icon and optional actions.
class MpNote extends StatelessWidget {
  const MpNote({
    super.key,
    required this.tone,
    required this.icon,
    required this.child,
    this.actions = const [],
  });

  final Tone tone;
  final MacPoolIconData icon;
  final Widget child;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final ink = tone.ink(t);
    // A phone: text actions go under the text (the design's `.android
    // .note` wraps); icon buttons (dismiss) stay on the right.
    final phone = context.mpLayout.phone;
    final below = phone
        ? [for (final a in actions) if (a is! MpIconButton) a]
        : const <Widget>[];
    final right = phone
        ? [for (final a in actions) if (a is MpIconButton) a]
        : actions;
    return Semantics(
      liveRegion: true,
      container: true,
      // The text and a single action stay separate nodes.
      explicitChildNodes: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: tone.tint(t),
          borderRadius: BorderRadius.circular(MacPoolMetrics.radiusSm),
        ),
        child: DefaultTextStyle(
          style: context.mpText.footnote.copyWith(color: ink),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 0),
                child: MacPoolIcon(icon, size: 16, color: ink),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: below.isEmpty
                    ? _balanced(phone, child)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _balanced(phone, child),
                          Wrap(spacing: 16, children: below),
                        ],
                      ),
              ),
              for (final a in right) ...[const SizedBox(width: 8), a],
            ],
          ),
        ),
      ),
    );
  }
}

/// A plain [Text] child as an [MpBalancedText] on a phone.
Widget _balanced(bool phone, Widget child) {
  if (!phone || child is! Text || child.data == null) return child;
  return MpBalancedText(child.data!,
      key: child.key, style: child.style, textAlign: child.textAlign);
}

/// A text action inside an [MpNote] (inherits the note's colour, bold).
class MpNoteAction extends StatelessWidget {
  const MpNoteAction(
      {super.key,
      required this.label,
      required this.onPressed,
      this.icon,
      this.trailingIcon,
      this.semanticLabel});

  final String label;
  final VoidCallback? onPressed;
  final MacPoolIconData? icon;
  final MacPoolIconData? trailingIcon;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    final color = onPressed == null ? context.mp.textTertiary : style.color;
    return MpPressable(
      onTap: onPressed,
      semanticLabel: semanticLabel,
      builder: (context, hover, pressed) => ConstrainedBox(
        constraints: BoxConstraints(
            minHeight: math.max(24, context.mpLayout.minTarget)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              MacPoolIcon(icon!, size: 16, color: color),
              const SizedBox(width: 4),
            ],
            Text(label,
                style: style.copyWith(
                  color: color,
                  fontWeight: MacPoolMetrics.weightSemibold,
                  decoration: hover ? TextDecoration.underline : null,
                  decorationColor: color,
                )),
            if (trailingIcon != null) ...[
              const SizedBox(width: 4),
              MacPoolIcon(trailingIcon!, size: 16, color: color),
            ],
          ],
        ),
      ),
    );
  }
}

/// `.switch`: 40 x 24. [onChanged] null: disabled (dimmed).
class MpSwitch extends StatelessWidget {
  const MpSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    this.tooltip,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String label;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final enabled = onChanged != null;
    return Semantics(
      toggled: value,
      label: label,
      child: MpPressable(
        onTap: enabled ? () => onChanged!(!value) : null,
        tooltip: tooltip,
        builder: (context, hover, pressed) {
          Widget track = AnimatedContainer(
            duration: MacPoolMetrics.duration2,
            curve: MacPoolMetrics.easeStandard,
            width: 40,
            height: 24,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: value ? t.accentFill : t.switchOff,
              borderRadius: BorderRadius.circular(MacPoolMetrics.radiusFull),
            ),
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 20,
              height: 20,
              decoration: const BoxDecoration(
                color: MacPoolTokens.white,
                shape: BoxShape.circle,
              ),
            ),
          );
          // Touch screens: the track in a 48 x 44 target.
          if (context.mpLayout.touch) {
            track = SizedBox(
                width: 48,
                height: MacPoolLayout.touchTarget,
                child: Center(child: track));
          }
          return Opacity(opacity: enabled ? 1 : 0.55, child: track);
        },
      ),
    );
  }
}

/// A turning `loader-circle` icon.
class MpSpinner extends StatefulWidget {
  const MpSpinner({super.key, this.size = 16, this.color});

  final double size;
  final Color? color;

  @override
  State<MpSpinner> createState() => _MpSpinnerState();
}

class _MpSpinnerState extends State<MpSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(
        turns: _c,
        child: MacPoolIcon(MacPoolIcons.loaderCircle,
            size: widget.size, color: widget.color),
      );
}

/// `.skeleton`: a pulsing placeholder card.
class MpSkeletonCard extends StatelessWidget {
  const MpSkeletonCard({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    Widget bar(double w, double h, {double r = MacPoolMetrics.radiusXs}) =>
        Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
              color: t.muted, borderRadius: BorderRadius.circular(r)),
        );
    return Container(
      constraints: const BoxConstraints(minHeight: 220),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(MacPoolMetrics.radiusLg),
      ),
      child: LayoutBuilder(
        builder: (context, c) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              bar(64, 48),
              const SizedBox(width: 8),
              bar(c.maxWidth * 0.48, 16),
            ]),
            const SizedBox(height: 12),
            bar(c.maxWidth * 0.72, 16),
            const SizedBox(height: 12),
            bar(c.maxWidth * 0.72, 16),
            const SizedBox(height: 40),
            Align(
              alignment: Alignment.centerRight,
              child: bar(116, 36, r: MacPoolMetrics.radiusFull),
            ),
          ],
        ),
      ),
    );
  }
}

/// `.block`: a rounded surface with a heading row and content.
class MpBlock extends StatelessWidget {
  const MpBlock({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
    this.gap = 12,
  });

  final String title;
  final Widget? trailing;
  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final heading = Semantics(
      header: true,
      child: Text(title, style: context.mpText.headline),
    );
    return Container(
      // The design's `.android .block`: 16 on a phone.
      padding: EdgeInsets.all(context.mpLayout.phone ? 16 : 20),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(MacPoolMetrics.radiusLg),
      ),
      child: DefaultTextStyle(
        style: context.mpText.callout,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 32),
              // A phone: the trailing part goes under the title when both
              // do not fit.
              child: context.mpLayout.phone && trailing != null
                  ? Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 4,
                      children: [heading, trailing!],
                    )
                  : Row(
                      children: [
                        Expanded(child: heading),
                        if (trailing != null) ...[
                          const SizedBox(width: 12),
                          trailing!,
                        ],
                      ],
                    ),
            ),
            for (final c in children) ...[SizedBox(height: gap), c],
          ],
        ),
      ),
    );
  }
}

/// A thin separator line (`hr`).
class MpSeparator extends StatelessWidget {
  const MpSeparator({super.key});

  @override
  Widget build(BuildContext context) =>
      Container(height: 1, color: context.mp.separator);
}

/// `.copy`: copies the value [read] returns and shows "Copied" for a
/// moment. The value is read on the click only and never kept in the
/// widget, its key or its semantics.
class MpCopyButton extends StatefulWidget {
  const MpCopyButton({
    super.key,
    required this.read,
    required this.label,
    this.enabled = true,
  });

  final String Function() read;

  /// Accessible name, e.g. "Copy device code". Never the value.
  final String label;
  final bool enabled;

  /// How long "Copied" stays.
  static const confirmFor = Duration(seconds: 2);

  @override
  State<MpCopyButton> createState() => _MpCopyButtonState();
}

class _MpCopyButtonState extends State<MpCopyButton> {
  Timer? _timer;
  bool _copied = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.read()));
    if (!mounted) return;
    _timer?.cancel();
    setState(() => _copied = true);
    _timer = Timer(MpCopyButton.confirmFor, () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    if (_copied) {
      final t = context.mp;
      return Semantics(
        liveRegion: true,
        label: s[S.copied],
        excludeSemantics: true,
        child: Container(
          height: math.max(32, context.mpLayout.minTarget),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MacPoolIcon(MacPoolIcons.check, size: 16, color: t.success),
              const SizedBox(width: 4),
              Text(s[S.copied],
                  style: context.mpText.footnote.copyWith(color: t.success)),
            ],
          ),
        ),
      );
    }
    return MpIconButton(
      icon: MacPoolIcons.copy,
      label: widget.label,
      onPressed: widget.enabled ? _copy : null,
    );
  }
}

/// One line of connection details: a label, the value in monospace and a
/// copy button. A [secret] value is masked until revealed; masked, neither
/// the screen nor the semantics tree carries it.
class MpCredentialRow extends StatefulWidget {
  const MpCredentialRow({
    super.key,
    required this.label,
    required this.value,
    this.secret = false,
    this.hint,
  });

  final String label;
  final String value;
  final bool secret;
  final String? hint;

  static const mask = '••••••••••';

  @override
  State<MpCredentialRow> createState() => _MpCredentialRowState();

  // The value stays out of debug output.
  @override
  String toStringShort() => 'MpCredentialRow($label)';
}

class _MpCredentialRowState extends State<MpCredentialRow> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final masked = widget.secret && !_revealed;
    final valueStyle = text.mono(MacPoolMetrics.textBody, color: t.text);
    final Widget value = masked
        ? Semantics(
            label: s[S.passwordHidden],
            excludeSemantics: true,
            child: Text(MpCredentialRow.mask,
                maxLines: 1,
                style: valueStyle.copyWith(letterSpacing: 1)),
          )
        : Text(widget.value,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: valueStyle);
    final buttons = [
      if (widget.secret)
        MpIconButton(
          icon: _revealed ? MacPoolIcons.eyeOff : MacPoolIcons.eye,
          label: _revealed ? s[S.hidePassword] : s[S.showPassword],
          onPressed: () => setState(() => _revealed = !_revealed),
        ),
      MpCopyButton(
        read: () => widget.value,
        label: s.f(S.copyItem, {'item': widget.label}),
      ),
    ];
    final labelText = Text(widget.label,
        style: text.callout.copyWith(color: t.textSecondary));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A phone: the label above, the value with its buttons under it, so
        // that a long value is not cut off.
        if (context.mpLayout.phone) ...[
          labelText,
          Row(
            children: [
              Expanded(
                child: Align(alignment: Alignment.centerLeft, child: value),
              ),
              const SizedBox(width: 4),
              ...buttons,
            ],
          ),
        ] else
          Row(
            children: [
              Expanded(child: labelText),
              const SizedBox(width: 12),
              Flexible(flex: 2, child: Align(
                alignment: Alignment.centerRight,
                child: value,
              )),
              const SizedBox(width: 4),
              ...buttons,
            ],
          ),
        if (widget.hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(widget.hint!, style: text.footnote),
          ),
      ],
    );
  }
}

/// `.rows`: children separated by thin lines.
class MpRows extends StatelessWidget {
  const MpRows({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: MpSeparator(),
            ),
          children[i],
        ],
      ],
    );
  }
}

/// A label on the left and a value on the right; they wrap onto two lines
/// when there is not enough room.
class MpFactRow extends StatelessWidget {
  const MpFactRow({
    super.key,
    required this.label,
    required this.value,
    this.tone,
  });

  final String label;
  final String value;
  final Tone? tone;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final text = context.mpText;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 12,
      children: [
        Text(label, style: text.callout.copyWith(color: t.textSecondary)),
        Text(value,
            style: text.callout
                .copyWith(color: tone == null ? t.text : tone!.ink(t))),
      ],
    );
  }
}

/// Points with small dots (`.points`).
class MpPoints extends StatelessWidget {
  const MpPoints({super.key, required this.points});

  final List<String> points;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final style = context.mpText.callout.copyWith(color: t.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < points.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Centred on the first line (14px text, line height 1.65).
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 10, 10, 0),
                child: MpDot(color: t.textSecondary, size: 4),
              ),
              Expanded(child: mpParagraph(context, points[i], style: style)),
            ],
          ),
        ],
      ],
    );
  }
}

/// The browser could not be opened: the address to copy.
class MpOpenFailedNote extends StatefulWidget {
  const MpOpenFailedNote({super.key, required this.url, this.message});

  final String url;

  /// Null: "The browser could not be opened. Copy this address ...".
  final String? message;

  @override
  State<MpOpenFailedNote> createState() => _MpOpenFailedNoteState();
}

class _MpOpenFailedNoteState extends State<MpOpenFailedNote> {
  bool _copied = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final t = context.mp;
    return MpNote(
      tone: Tone.warning,
      icon: MacPoolIcons.triangleAlert,
      actions: [
        MpNoteAction(
          label: _copied ? s[S.copied] : s[S.copy],
          icon: _copied ? MacPoolIcons.check : MacPoolIcons.copy,
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: widget.url));
            if (!mounted) return;
            _timer?.cancel();
            setState(() => _copied = true);
            _timer = Timer(MpCopyButton.confirmFor, () {
              if (mounted) setState(() => _copied = false);
            });
          },
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message ?? s[S.openFailed]),
          const SizedBox(height: 4),
          Text(widget.url,
              style: context.mpText
                  .mono(MacPoolMetrics.textCaption, color: t.text)),
        ],
      ),
    );
  }
}

/// One choice of an [MpSegmented].
class MpSegment<T> {
  const MpSegment(this.value, this.label, {this.icon, this.key});

  final T value;
  final String label;
  final MacPoolIconData? icon;
  final Key? key;
}

/// `.seg`: a segmented control; the chosen segment is raised.
class MpSegmented<T> extends StatelessWidget {
  const MpSegmented({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final List<MpSegment<T>> segments;
  final T value;
  final ValueChanged<T>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final text = context.mpText;
    // A phone: the segments share the width and their labels may wrap.
    final phone = context.mpLayout.phone;
    return Semantics(
      label: semanticLabel,
      container: semanticLabel != null,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: t.fill,
          borderRadius: BorderRadius.circular(
              phone ? MacPoolMetrics.radiusLg : MacPoolMetrics.radiusFull),
        ),
        child: _intrinsicHeightIf(phone, Row(
          mainAxisSize: phone ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment:
              phone ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
          children: [
            for (final seg in segments)
              _expandIf(phone, Semantics(
                key: seg.key,
                selected: seg.value == value,
                inMutuallyExclusiveGroup: true,
                child: MpPressable(
                  semanticLabel: seg.label,
                  onTap: onChanged == null
                      ? null
                      : () {
                          if (seg.value != value) onChanged!(seg.value);
                        },
                  builder: (context, hover, pressed) {
                    final chosen = seg.value == value;
                    final color =
                        chosen || hover ? t.text : t.textSecondary;
                    return AnimatedContainer(
                      duration: MacPoolMetrics.duration2,
                      constraints: BoxConstraints(
                          minHeight:
                              math.max(28, context.mpLayout.minTarget)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: chosen
                            ? t.raise
                            : hover
                                ? t.hover
                                : null,
                        borderRadius: BorderRadius.circular(phone
                            ? MacPoolMetrics.radiusMd
                            : MacPoolMetrics.radiusFull),
                        boxShadow: chosen ? t.elevThumb : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (seg.icon != null) ...[
                            MacPoolIcon(seg.icon!, size: 14, color: color),
                            const SizedBox(width: 4),
                          ],
                          _expandIf(
                            phone,
                            ExcludeSemantics(
                              child: Text(seg.label,
                                  maxLines: phone ? 2 : 1,
                                  textAlign: TextAlign.center,
                                  style: text.footnote.copyWith(
                                      color: color,
                                      height: 1.35,
                                      fontWeight: chosen
                                          ? MacPoolMetrics.weightSemibold
                                          : MacPoolMetrics.weightNormal)),
                            ),
                            flexible: true,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              )),
          ],
        )),
      ),
    );
  }
}

/// [child] in an [IntrinsicHeight] when [wrap] (a row that stretches its
/// children to the tallest).
Widget _intrinsicHeightIf(bool wrap, Widget child) =>
    wrap ? IntrinsicHeight(child: child) : child;

/// [child] in an [Expanded] (or, [flexible], a [Flexible]) when [expand].
Widget _expandIf(bool expand, Widget child, {bool flexible = false}) {
  if (!expand) return child;
  return flexible ? Flexible(child: child) : Expanded(child: child);
}

/// `.option`: a radio choice in a bordered row.
class MpOption extends StatelessWidget {
  const MpOption({
    super.key,
    required this.selected,
    required this.onTap,
    required this.label,
    this.trailing,
    this.semanticLabel,
  });

  final bool selected;
  final VoidCallback? onTap;
  final String label;
  final String? trailing;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final text = context.mpText;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: MpPressable(
        onTap: onTap,
        semanticLabel: semanticLabel ??
            (trailing == null ? label : '$label, $trailing'),
        builder: (context, hover, pressed) => AnimatedContainer(
          duration: MacPoolMetrics.duration1,
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: selected ? t.accentSoft : t.raise,
            borderRadius: BorderRadius.circular(MacPoolMetrics.radiusMd),
            border: Border.all(
                color: selected || hover ? t.accent : t.lineStrong,
                width: selected ? 2 : 1),
          ),
          child: ExcludeSemantics(
            child: Row(
              children: [
                Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: t.field,
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: selected ? t.accent : t.lineStrong,
                        width: selected ? 5 : 1),
                  ),
                ),
                const SizedBox(width: 12),
                // A phone: the label wraps rather than overflow.
                _expandIf(
                  context.mpLayout.phone,
                  Text(label,
                      style: text.callout.copyWith(
                          fontWeight: MacPoolMetrics.weightSemibold)),
                ),
                if (context.mpLayout.phone)
                  const SizedBox(width: 12)
                else
                  const Spacer(),
                if (trailing != null)
                  Text(trailing!, style: text.callout),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// `.emblem`: an icon in a tinted circle.
class MpEmblem extends StatelessWidget {
  const MpEmblem(
      {super.key, required this.icon, this.tone, this.size = 64, this.busy = false});

  final MacPoolIconData icon;

  /// Null: grey.
  final Tone? tone;
  final double size;

  /// A turning spinner in place of the icon.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final ink = tone?.ink(t) ?? t.textSecondary;
    final iconSize = size >= 48 ? size / 2 : size * 0.5;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
          color: tone?.tint(t) ?? t.fill, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: busy
          ? MpSpinner(size: iconSize, color: ink)
          : MacPoolIcon(icon, size: iconSize, color: ink),
    );
  }
}

/// A row of a settings block: a title, a line under it and an action.
class MpPrefRow extends StatelessWidget {
  const MpPrefRow({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final text = context.mpText;
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title,
            style: text.callout
                .copyWith(fontWeight: MacPoolMetrics.weightSemibold)),
        if (subtitle != null)
          Text(subtitle!, style: text.footnote.copyWith(color: t.textSecondary)),
      ],
    );
    if (trailing == null) return label;
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 360) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [label, const SizedBox(height: 8), trailing!],
        );
      }
      return Row(
        children: [
          Expanded(child: label),
          const SizedBox(width: 16),
          trailing!,
        ],
      );
    });
  }
}

/// `.alertloader`: a placeholder for a line of a list while it loads.
class MpLineSkeleton extends StatelessWidget {
  const MpLineSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    Widget bar(double f, {Alignment a = Alignment.centerLeft}) => Align(
          alignment: a,
          child: FractionallySizedBox(
            widthFactor: f,
            child: Container(
              height: 12,
              decoration: BoxDecoration(
                color: t.muted,
                borderRadius: BorderRadius.circular(MacPoolMetrics.radiusFull),
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(MacPoolMetrics.radiusMd),
      ),
      child: Column(
        children: [
          bar(0.8),
          const SizedBox(height: 12),
          bar(1),
          const SizedBox(height: 12),
          bar(0.52, a: Alignment.centerRight),
        ],
      ),
    );
  }
}

/// A paragraph that does not leave a word or a character or two alone on
/// its last line: when it would, it is laid out a little narrower so that
/// the lines come out more even (CSS `text-wrap: balance`, which Flutter
/// lacks). Used on a phone, where narrow columns make such lines common.
class MpBalancedText extends StatelessWidget {
  const MpBalancedText(this.text, {super.key, this.style, this.textAlign});

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final align = textAlign ?? TextAlign.start;
    Widget plain() => Text(text, style: style, textAlign: textAlign);
    return LayoutBuilder(builder: (context, c) {
      if (!c.hasBoundedWidth || c.maxWidth <= 0) return plain();
      final merged = DefaultTextStyle.of(context).style.merge(style);
      final scaler = MediaQuery.textScalerOf(context);
      final direction = Directionality.of(context);
      List<LineMetrics> lines(double width) {
        final p = TextPainter(
          text: TextSpan(text: text, style: merged),
          textDirection: direction,
          textScaler: scaler,
          textAlign: align,
        )..layout(maxWidth: width);
        final m = p.computeLineMetrics();
        p.dispose();
        return m;
      }

      final full = lines(c.maxWidth);
      if (full.length < 2 || full.last.width > c.maxWidth * 0.25) {
        return plain();
      }
      // The narrowest width that keeps the number of lines.
      var lo = c.maxWidth * 0.6, hi = c.maxWidth;
      for (var i = 0; i < 12; i++) {
        final mid = (lo + hi) / 2;
        if (lines(mid).length == full.length) {
          hi = mid;
        } else {
          lo = mid;
        }
      }
      final box = SizedBox(width: math.min(c.maxWidth, hi + 1), child: plain());
      return Align(
        widthFactor: 1,
        alignment: align == TextAlign.center
            ? Alignment.topCenter
            : AlignmentDirectional.topStart,
        child: box,
      );
    });
  }
}

/// [text] as an [MpBalancedText] on a phone, else a plain [Text].
Widget mpParagraph(BuildContext context, String text,
        {TextStyle? style, TextAlign? textAlign, Key? key}) =>
    context.mpLayout.phone
        ? MpBalancedText(text, key: key, style: style, textAlign: textAlign)
        : Text(text, key: key, style: style, textAlign: textAlign);
