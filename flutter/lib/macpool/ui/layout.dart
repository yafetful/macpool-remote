import 'package:flutter/widgets.dart';

// How the screens are laid out: for a desktop window used with a pointer,
// for a tablet used by touch, or for a phone. The components read it to
// size their touch targets (44 logical pixels on touch screens, the
// design's `.android` rules), to turn hover tooltips into long-press ones,
// and, on a phone, to use the design's compact spacing and to show dialogs
// as bottom sheets. Without a [MacPoolLayoutScope] everything is laid out
// for the desktop, as before.

/// The layout the components follow.
@immutable
class MacPoolLayout {
  const MacPoolLayout({this.touch = false, this.phone = false});

  /// A desktop window with a pointer (the default).
  static const desktop = MacPoolLayout();

  /// The desktop screens on a touch screen (a tablet): touch targets of at
  /// least [touchTarget], long-press tooltips.
  static const tablet = MacPoolLayout(touch: true);

  /// A phone: touch, compact spacing, dialogs as bottom sheets.
  static const phoneLayout = MacPoolLayout(touch: true, phone: true);

  /// The smallest touch target on touch screens.
  static const touchTarget = 44.0;

  /// Used by touch: every control is at least [touchTarget] square, and
  /// tooltips open on a long press.
  final bool touch;

  /// A phone: compact spacing, one column, dialogs as bottom sheets.
  final bool phone;

  /// The smallest height and width of a control.
  double get minTarget => touch ? touchTarget : 0;

  @override
  bool operator ==(Object other) =>
      other is MacPoolLayout && other.touch == touch && other.phone == phone;

  @override
  int get hashCode => Object.hash(touch, phone);
}

/// Provides the [MacPoolLayout] to the subtree.
class MacPoolLayoutScope extends InheritedWidget {
  const MacPoolLayoutScope(
      {super.key, required this.layout, required super.child});

  final MacPoolLayout layout;

  static MacPoolLayout of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MacPoolLayoutScope>()?.layout ??
      MacPoolLayout.desktop;

  @override
  bool updateShouldNotify(MacPoolLayoutScope oldWidget) =>
      oldWidget.layout != layout;
}

extension MacPoolLayoutContext on BuildContext {
  MacPoolLayout get mpLayout => MacPoolLayoutScope.of(this);
}
