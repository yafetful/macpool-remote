import 'package:flutter/material.dart';

import 'icons.dart';
import 'layout.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

// Pop-up menus (`.menu`): the language picker and the account menu. They
// use the host app's Navigator overlay.

/// One entry of [showMpMenu].
class MpMenuItem<T> {
  const MpMenuItem(this.value, this.label,
      {this.icon, this.checked = false, this.enabled = true});

  final T value;
  final String label;
  final MacPoolIconData? icon;
  final bool checked;
  final bool enabled;
}

/// Opens a menu next to the widget of [anchorContext].
Future<T?> showMpMenu<T>(
  BuildContext anchorContext,
  List<MpMenuItem<T>> items, {
  bool above = false,
}) {
  final box = anchorContext.findRenderObject()! as RenderBox;
  final overlay =
      Navigator.of(anchorContext).overlay!.context.findRenderObject()!
          as RenderBox;
  final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
  final rect = topLeft & box.size;
  final t = anchorContext.mp;
  final text = anchorContext.mpText;
  // Touch screens: rows of 48.
  final itemHeight = anchorContext.mpLayout.touch ? 48.0 : 36.0;
  final menuHeight = items.length * itemHeight + 16;
  final position = RelativeRect.fromRect(
    above
        ? Rect.fromLTWH(rect.left, rect.top - menuHeight - 4, rect.width, 0)
        : Rect.fromLTWH(rect.left, rect.bottom + 4, rect.width, 0),
    Offset.zero & overlay.size,
  );
  return showMenu<T>(
    context: anchorContext,
    position: position,
    color: t.raise,
    surfaceTintColor: Colors.transparent,
    elevation: 8,
    shadowColor: Colors.black.withOpacity(t.isDark ? 0.6 : 0.2),
    constraints: const BoxConstraints(minWidth: 200, maxWidth: 280),
    shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MacPoolMetrics.radiusMd)),
    items: [
      for (final item in items)
        PopupMenuItem<T>(
          value: item.value,
          enabled: item.enabled,
          height: itemHeight,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              if (item.icon != null) ...[
                MacPoolIcon(item.icon!, size: 16, color: t.textSecondary),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(item.label,
                    style: text.callout.copyWith(
                        color: item.enabled ? t.text : t.textTertiary)),
              ),
              if (item.checked)
                MacPoolIcon(MacPoolIcons.check, size: 16, color: t.accent),
            ],
          ),
        ),
    ],
  );
}

/// `.lang`: the current language with a menu to change it.
class LanguagePicker extends StatelessWidget {
  const LanguagePicker(
      {super.key, required this.language, required this.onChanged});

  final MacPoolLanguage language;
  final ValueChanged<MacPoolLanguage> onChanged;

  static String nameOf(MacPoolStrings s, MacPoolLanguage l) =>
      l == MacPoolLanguage.zh ? s[S.languageZh] : s[S.languageEn];

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final t = context.mp;
    return Builder(
      builder: (anchor) => MpPressable(
        semanticLabel: s[S.language],
        onTap: () async {
          final chosen = await showMpMenu<MacPoolLanguage>(anchor, [
            for (final l in MacPoolLanguage.values)
              MpMenuItem(l, nameOf(s, l), checked: l == language),
          ]);
          if (chosen != null && chosen != language) onChanged(chosen);
        },
        builder: (context, hover, pressed) {
          final color = hover ? t.text : t.textSecondary;
          return ConstrainedBox(
            constraints: BoxConstraints(
                minHeight: context.mpLayout.touch
                    ? MacPoolLayout.touchTarget
                    : 32),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MacPoolIcon(MacPoolIcons.languages, size: 16, color: color),
                const SizedBox(width: 4),
                Text(nameOf(s, language),
                    style: context.mpText.footnote.copyWith(color: color)),
                const SizedBox(width: 2),
                MacPoolIcon(MacPoolIcons.chevronDown, size: 14, color: color),
              ],
            ),
          );
        },
      ),
    );
  }
}
