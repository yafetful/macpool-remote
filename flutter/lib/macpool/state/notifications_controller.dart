// Notifications: the portal's client API document, sections 1 (intervals),
// 4 (`unread`) and 8.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/macpool/api/api.dart';

import 'session_controller.dart';

enum NotificationListStatus {
  /// Signed out, or signed in and never loaded.
  idle,

  /// The first load is under way.
  loading,

  /// There is a list to show (possibly empty, possibly stale: see
  /// [NotificationsController.isStale]).
  ready,

  /// Nothing to show and the last load failed: see
  /// [NotificationsController.lastFailure].
  failed,
}

/// One notification as shown, with its read state after local changes.
@immutable
class NotificationEntry {
  const NotificationEntry(this.notification, {required this.read});

  final PortalNotification notification;

  /// Read on the portal, or marked read here.
  final bool read;

  int get id => notification.id;
  NotificationKind get kind => notification.kind;

  /// One of the kinds the document asks the client to show natively.
  /// Every other kind is shown as "You have a new notification, view it on
  /// the web" and opens [webPath].
  bool get shownNatively => kind != NotificationKind.other;

  /// The portal page for kinds not shown natively; null otherwise.
  String? get webPath => shownNatively ? null : WebPaths.notifications;

  @override
  String toString() =>
      'NotificationEntry($id, ${notification.rawKind ?? kind.name}, '
      'read: $read)';
}

class _Mark {
  _Mark({required this.epoch, required this.counted, required this.all});

  /// [NotificationsController]'s count epoch when the mark was made.
  final int epoch;

  /// How much the shown unread count was lowered by this mark.
  final int counted;

  /// Mark-all: the shown unread count is 0 while it lasts.
  final bool all;

  /// Sequence number when the portal confirmed it; null while in flight.
  int? doneSeq;
}

/// The notification list and the unread count.
///
/// The list is read with `GET /api/notifications` when the panel opens
/// ([load]) and when the unread count changes. The count comes with the
/// account summary that [MachinesController] already reads every 60
/// seconds and reports to [SessionController]; this object only listens
/// to the session and adds no poll of its own.
///
/// Marking read is optimistic: the entry shows read at once and goes back
/// if the call fails. A failed load keeps the previous list, marked stale.
/// Only 401 `not_signed_in` signs out (via
/// [SessionController.handleSignedOut]); signing out clears everything.
class NotificationsController extends ChangeNotifier {
  NotificationsController({
    required this.api,
    required this.session,
    Now? now,
  }) : _now = now ?? DateTime.now {
    _gen = session.generation;
    session.addListener(_onSession);
    _onSession();
  }

  final MacPoolApi api;
  final SessionController session;
  final Now _now;

  bool _disposed = false;
  late int _gen;

  List<PortalNotification>? _list;
  NotificationListStatus _status = NotificationListStatus.idle;
  NotificationListStatus get status => _status;

  bool _stale = false;

  /// The list shown is not from the last load: the last load failed.
  bool get isStale => _stale;

  DateTime? _lastSuccessAt;
  DateTime? get lastSuccessAt => _lastSuccessAt;

  MacPoolApiException? _lastFailure;

  /// Why the last load failed; null after a successful one.
  MacPoolApiException? get lastFailure => _lastFailure;

  MacPoolApiException? _lastMarkFailure;

  /// Why the last mark-read call failed (its change has been undone); null
  /// after a successful one.
  MacPoolApiException? get lastMarkFailure => _lastMarkFailure;

  Future<void>? _inFlight;
  bool _again = false;

  /// A load is in flight.
  bool get loading => _inFlight != null;

  int _seq = 0;
  final Map<int, List<_Mark>> _marks = {};

  // The unread count: the account's value, lowered by marks made since it
  // last changed.
  int? _accountUnread;
  int _epoch = 0;
  int _adjust = 0;
  int _zeroing = 0;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// The notifications, newest first, with local read changes applied.
  List<NotificationEntry> get entries => List.unmodifiable([
        for (final n in _list ?? const <PortalNotification>[])
          NotificationEntry(n, read: n.read || _marks.containsKey(n.id)),
      ]);

  /// The unread count to show: the account summary's `unread`, lowered at
  /// once by marking read here. Null while no account summary is known.
  int? get unreadCount {
    final u = _accountUnread;
    if (u == null) return null;
    if (_zeroing > 0) return 0;
    return math.max(0, u - _adjust);
  }

  // ---------------------------------------------------------------------
  // Session changes

  void _onSession() {
    if (_disposed) return;
    if (session.generation != _gen || !session.isSignedIn) {
      _gen = session.generation;
      _reset();
      if (!session.isSignedIn) return;
    }
    final u = session.account?.unread;
    if (u == null || u == _accountUnread) return;
    final first = _accountUnread == null;
    _accountUnread = u;
    _epoch++;
    _adjust = 0;
    _zeroing = 0;
    _notify();
    // The first count known is the baseline; a change after it reloads.
    if (!first) unawaited(load());
  }

  void _reset() {
    final hadSomething = _list != null ||
        _accountUnread != null ||
        _status != NotificationListStatus.idle;
    _list = null;
    _status = NotificationListStatus.idle;
    _stale = false;
    _lastSuccessAt = null;
    _lastFailure = null;
    _lastMarkFailure = null;
    _inFlight = null;
    _again = false;
    _marks.clear();
    _accountUnread = null;
    _epoch++;
    _adjust = 0;
    _zeroing = 0;
    if (hadSomething) _notify();
  }

  // ---------------------------------------------------------------------
  // Loading

  /// Reads the list now (the panel opens). While a load is in flight, one
  /// more follows it, so that the result is never older than the call.
  Future<void> load() {
    if (_disposed || !session.isSignedIn) return Future.value();
    final inFlight = _inFlight;
    if (inFlight != null) {
      _again = true;
      return inFlight;
    }
    if (_list == null) _status = NotificationListStatus.loading;
    final f = _load(session.generation);
    _inFlight = f;
    _notify();
    return f;
  }

  Future<void> _load(int gen) async {
    final seq = ++_seq;
    List<PortalNotification>? list;
    MacPoolApiException? error;
    try {
      list = await api.getNotifications();
    } on MacPoolApiException catch (e) {
      error = e;
    } on StateError {
      // No token: signed out meanwhile.
      return;
    }
    if (_disposed || gen != session.generation) return;
    _inFlight = null;
    if (error != null) {
      if (error.kind == ApiFailureKind.signedOut) {
        await session.handleSignedOut(generation: gen);
        return;
      }
      _lastFailure = error;
      if (_list == null) {
        _status = NotificationListStatus.failed;
      } else {
        _stale = true;
      }
    } else {
      _list = list;
      _status = NotificationListStatus.ready;
      _stale = false;
      _lastFailure = null;
      _lastSuccessAt = _now();
      // Marks the portal had confirmed before this load started are in the
      // list now.
      for (final id in _marks.keys.toList()) {
        final marks = _marks[id]!
          ..removeWhere((m) => m.doneSeq != null && m.doneSeq! < seq);
        if (marks.isEmpty) _marks.remove(id);
      }
    }
    _notify();
    if (_again) {
      _again = false;
      unawaited(load());
    }
  }

  // ---------------------------------------------------------------------
  // Marking read

  bool _shownUnread(int id) {
    for (final n in _list ?? const <PortalNotification>[]) {
      if (n.id == id) return !n.read && !_marks.containsKey(id);
    }
    return false;
  }

  /// Marks one notification read: shown read at once, undone if
  /// `POST /api/notifications/{id}/read` fails. Returns whether it
  /// succeeded (true without a call when it is already shown read).
  Future<bool> markRead(int id) async {
    if (_disposed || !session.isSignedIn) return false;
    if (!_shownUnread(id)) return true;
    final mark = _Mark(epoch: _epoch, counted: 1, all: false);
    _marks.putIfAbsent(id, () => []).add(mark);
    _adjust += 1;
    _notify();
    final gen = session.generation;
    try {
      await api.markNotificationRead(id);
    } on MacPoolApiException catch (e) {
      if (_disposed || gen != session.generation) return false;
      _undo([id], mark);
      _lastMarkFailure = e;
      _notify();
      if (e.kind == ApiFailureKind.signedOut) {
        await session.handleSignedOut(generation: gen);
      } else if (e.kind == ApiFailureKind.rejected &&
          e.code == ApiErrorCode.noSuchNotification) {
        // Gone from the portal: read the list again.
        unawaited(load());
      }
      return false;
    } on StateError {
      return false;
    }
    if (_disposed || gen != session.generation) return false;
    mark.doneSeq = ++_seq;
    _lastMarkFailure = null;
    _notify();
    return true;
  }

  /// Marks every notification read: all shown read and the count 0 at
  /// once, undone if `POST /api/notifications/read` fails. Returns whether
  /// it succeeded (true without a call when nothing is unread).
  Future<bool> markAllRead() async {
    if (_disposed || !session.isSignedIn) return false;
    final ids = [
      for (final n in _list ?? const <PortalNotification>[])
        if (_shownUnread(n.id)) n.id,
    ];
    final count = unreadCount;
    if (ids.isEmpty && count == 0) return true;
    final mark = _Mark(epoch: _epoch, counted: 0, all: true);
    for (final id in ids) {
      _marks.putIfAbsent(id, () => []).add(mark);
    }
    _zeroing += 1;
    _notify();
    final gen = session.generation;
    try {
      await api.markAllNotificationsRead();
    } on MacPoolApiException catch (e) {
      if (_disposed || gen != session.generation) return false;
      _undo(ids, mark);
      _lastMarkFailure = e;
      _notify();
      if (e.kind == ApiFailureKind.signedOut) {
        await session.handleSignedOut(generation: gen);
      }
      return false;
    } on StateError {
      return false;
    }
    if (_disposed || gen != session.generation) return false;
    mark.doneSeq = ++_seq;
    _lastMarkFailure = null;
    _notify();
    return true;
  }

  void _undo(List<int> ids, _Mark mark) {
    for (final id in ids) {
      final marks = _marks[id];
      if (marks == null) continue;
      marks.remove(mark);
      if (marks.isEmpty) _marks.remove(id);
    }
    // A count that changed meanwhile already includes the outcome.
    if (mark.epoch == _epoch) {
      _adjust -= mark.counted;
      if (mark.all) _zeroing -= 1;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    session.removeListener(_onSession);
    super.dispose();
  }

  @override
  String toString() => 'NotificationsController(${_status.name}, '
      '${_list?.length ?? 0} entries, unread: $unreadCount, stale: $_stale)';
}
