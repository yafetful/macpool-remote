import 'package:flutter/widgets.dart';

import 'icons.dart';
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

  bool get _isText => kind == ButtonKind.text || kind == ButtonKind.quiet;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final text = context.mpText;
    final enabled = onPressed != null && !busy;
    return MpPressable(
      onTap: enabled ? onPressed : null,
      semanticLabel: semanticLabel,
      tooltip: tooltip,
      builder: (context, hover, pressed) {
        final (double height, double hPad, double fontSize) = switch (size) {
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
        Color fg;
        Color? bg;
        Color? edge;
        if (_isText) {
          fg = kind == ButtonKind.quiet && !hover ? t.textSecondary : t.accent;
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
                maxLines: 1,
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
              minHeight: height, minWidth: minWidth ?? 0),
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
  const MpBadge({super.key, required this.label, required this.tone});

  final String label;
  final Tone tone;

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
          Text(label,
              maxLines: 1,
              style: context.mpText.caption.copyWith(
                  color: ink,
                  height: 1.35,
                  fontWeight: MacPoolMetrics.weightSemibold)),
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
      {super.key, required this.fraction, this.tone, this.semanticLabel});

  final double fraction;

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
        height: 4,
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
    return Semantics(
      liveRegion: true,
      container: true,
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
              Expanded(child: child),
              for (final a in actions) ...[const SizedBox(width: 8), a],
            ],
          ),
        ),
      ),
    );
  }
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
        constraints: const BoxConstraints(minHeight: 24),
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
        builder: (context, hover, pressed) => Opacity(
          opacity: enabled ? 1 : 0.55,
          child: AnimatedContainer(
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
          ),
        ),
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
