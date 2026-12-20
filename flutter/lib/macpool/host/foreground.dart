// Whether the MacPool home counts as in the foreground, for
// MachinesController.setActive(). No RustDesk imports; the desktop host
// feeds ForegroundTracker window_manager's events, the Android host feeds
// MobileForegroundTracker the app's lifecycle and its session page.

import 'package:flutter/widgets.dart' show AppLifecycleState;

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

/// Android: active while the app is resumed (in the foreground, with the
/// input focus) and no remote session page covers the MacPool home. As on
/// desktop, the machine list is not read every minute while the customer
/// works on a Mac or the app is in the background; coming back to the list
/// reads it at once.
class MobileForegroundTracker {
  MobileForegroundTracker(
      {required this.onChanged, AppLifecycleState? lifecycle})
      : _resumed = _isResumed(lifecycle);

  /// Called with the new value whenever [active] changes.
  final void Function(bool active) onChanged;

  bool _resumed;
  bool _sessionOpen = false;

  bool get active => _resumed && !_sessionOpen;

  /// Whether a session page is open (between [sessionOpened] and
  /// [sessionClosed]).
  bool get sessionOpen => _sessionOpen;

  /// Unknown at start-up (null) counts as resumed: the app was just opened.
  /// `inactive` (a system dialog or the notification shade in front, the
  /// app switcher) counts as not in the foreground, like a window that lost
  /// the focus on desktop; `hidden`, `paused` and `detached` likewise.
  static bool _isResumed(AppLifecycleState? state) =>
      state == null || state == AppLifecycleState.resumed;

  /// A new lifecycle state of the app.
  void lifecycle(AppLifecycleState state) =>
      _set(() => _resumed = _isResumed(state));

  /// A remote session page is about to be pushed over the home.
  void sessionOpened() => _set(() => _sessionOpen = true);

  /// The session page went away (its dispose reported the end), or opening
  /// it failed.
  void sessionClosed() => _set(() => _sessionOpen = false);

  void _set(void Function() change) {
    final before = active;
    change();
    if (active != before) onChanged(active);
  }
}
