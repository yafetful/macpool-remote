// Whether the main window counts as in the foreground, for
// MachinesController.setActive(). No RustDesk imports; the host feeds it
// window_manager's events.

/// Combines the main window's events into one flag: active while the window
/// is visible, not minimised and focused. A session window in front of it
/// makes it inactive, so the machine list is not read every minute while
/// the customer works on a Mac; focusing it again reads the list at once.
class ForegroundTracker {
  ForegroundTracker({required this.onChanged, bool focused = true})
      : _focused = focused;

  /// Called with the new value whenever [active] changes.
  final void Function(bool active) onChanged;

  bool _focused;
  bool _minimized = false;
  bool _visible = true;

  bool get active => _visible && !_minimized && _focused;

  /// The window got the focus. A window that gets the focus is shown and
  /// not minimised (the platforms send no separate "show" event).
  void focused() => _set(() {
        _focused = true;
        _visible = true;
        _minimized = false;
      });

  void blurred() => _set(() => _focused = false);

  void minimized() => _set(() => _minimized = true);

  void restored() => _set(() => _minimized = false);

  /// The close button: upstream hides the main window instead of closing
  /// it while the app keeps running.
  void hidden() => _set(() {
        _visible = false;
        _focused = false;
      });

  void _set(void Function() change) {
    final before = active;
    change();
    if (active != before) onChanged(active);
  }
}
