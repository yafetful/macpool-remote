// What the customer is told when a remote session could not be made or
// ended unexpectedly. RustDesk's session windows report what happened to a
// session (the host's bridge turns their calls into [SessionEvent]s); this
// controller finds the reason by reading the order again (the portal's
// client API document, section 7.3, notes 1 and 2) and exposes the result
// for the main window.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/macpool/api/api.dart';

import 'machines_controller.dart';
import 'session_controller.dart';

enum SessionEventKind {
  /// RustDesk showed a connection error in the session window (its message
  /// box, e.g. "Connection Error" or a rejected password).
  error,

  /// The session logged in (RustDesk's "Connected, waiting for image...").
  connected,

  /// The session's tab was closed (by the customer, or after an error).
  closed,
}

/// One report from a session window about the session with [peerId].
@immutable
class SessionEvent {
  const SessionEvent.error(
    this.peerId, {
    required this.type,
    required this.title,
    required this.text,
    this.connected = false,
  }) : kind = SessionEventKind.error;

  const SessionEvent.connected(this.peerId)
      : kind = SessionEventKind.connected,
        type = '',
        title = '',
        text = '',
        connected = true;

  const SessionEvent.closed(this.peerId, {this.connected = false})
      : kind = SessionEventKind.closed,
        type = '',
        title = '',
        text = '';

  final SessionEventKind kind;

  /// The RustDesk ID of the remote side, without spaces.
  final String peerId;

  /// RustDesk's message box type, title and text (untranslated), for
  /// [SessionEventKind.error].
  final String type;
  final String title;
  final String text;

  /// Whether the session had received the peer's information (it was
  /// connected) when this was reported.
  final bool connected;

  @override
  String toString() => 'SessionEvent(${kind.name}, $peerId'
      '${kind == SessionEventKind.error ? ', $type: $text' : ''})';
}

/// RustDesk's reason for a failure, from its untranslated message text.
enum UpstreamFailure {
  /// "Remote desktop is offline": the ID server has the ID, not online.
  offline,

  /// "ID does not exist": the ID server does not know the ID.
  idNotFound,

  /// "Failed to connect to rendezvous server", "Failed to connect via relay
  /// server: ...".
  relayUnreachable,

  /// "Timeout", or a system error that timed out.
  timeout,

  /// The password was rejected (message box type `re-input-password`).
  wrongPassword,

  /// "Reset by the peer", refused or reset connections.
  refused,

  /// Anything else: shown as RustDesk wrote it.
  other,
}

/// Maps RustDesk's message box [type] and [text] to [UpstreamFailure]. The
/// texts are the ones the Rust core sends (src/client.rs,
/// src/client/io_loop.rs; see client/INTEGRATION.md, item 9).
UpstreamFailure upstreamFailureOf(String type, String text) {
  if (type == 're-input-password') return UpstreamFailure.wrongPassword;
  final t = text.toLowerCase();
  if (t.contains('wrong password')) return UpstreamFailure.wrongPassword;
  if (t.contains('not exist')) return UpstreamFailure.idNotFound;
  if (t.contains('offline')) return UpstreamFailure.offline;
  if (t.contains('rendezvous') || t.contains('relay')) {
    return UpstreamFailure.relayUnreachable;
  }
  if (t.contains('timeout') || t.contains('timed out')) {
    return UpstreamFailure.timeout;
  }
  if (t.contains('reset by the peer') ||
      t.contains('refused') ||
      t.contains('connection reset') ||
      t.contains('10054') ||
      t.contains('10061')) {
    return UpstreamFailure.refused;
  }
  return UpstreamFailure.other;
}

/// Why a session failed or ended, as far as the client could find out.
enum OutcomeReason {
  /// Reading the order again; the reason is not known yet.
  checking,

  /// The order's traffic is used up (`rd_hub.traffic.exhausted`, or none):
  /// the relay cut the machine off.
  trafficExhausted,

  /// Acceleration was switched on by this client and settled less than
  /// [kRelayRegistrationDelay] before the failure: the Mac may not be
  /// registered on the relay yet.
  registering,

  /// The order's state no longer allows connecting: see
  /// [SessionOutcome.blockedStatus].
  orderBlocked,

  /// The order is no longer in the account (404 `no_such_order`).
  orderGone,

  /// The portal could not be reached, so the reason could not be checked.
  portalUnreachable,

  /// The Mac rejected the account's password: the customer changed
  /// RustDesk's password on the Mac (document section 7.2, item 4).
  wrongPassword,

  /// None of the above: RustDesk's own reason ([SessionOutcome.failure]).
  upstream,
}

/// What the main window shows about one session.
@immutable
class SessionOutcome {
  const SessionOutcome({
    required this.serial,
    required this.peerId,
    required this.orderId,
    required this.hadConnected,
    required this.reason,
    required this.failure,
    required this.upstreamText,
    this.blockedStatus,
  });

  /// Increases with every outcome shown, so the UI can tell a new one from
  /// an update of the same.
  final int serial;
  final String peerId;

  /// The order the session was started for; null for a session started
  /// with a device code.
  final String? orderId;

  /// True: the session had been connected and ended ("session ended");
  /// false: it never connected ("could not connect").
  final bool hadConnected;
  final OutcomeReason reason;

  /// RustDesk's last reported reason.
  final UpstreamFailure failure;

  /// RustDesk's last message text, as sent (untranslated).
  final String upstreamText;

  /// For [OutcomeReason.orderBlocked]: the order's status when read.
  final MachineStatus? blockedStatus;

  bool get isDeviceCode => orderId == null;

  SessionOutcome _copy({
    OutcomeReason? reason,
    MachineStatus? blockedStatus,
    bool? hadConnected,
    UpstreamFailure? failure,
    String? upstreamText,
  }) =>
      SessionOutcome(
        serial: serial,
        peerId: peerId,
        orderId: orderId,
        hadConnected: hadConnected ?? this.hadConnected,
        reason: reason ?? this.reason,
        failure: failure ?? this.failure,
        upstreamText: upstreamText ?? this.upstreamText,
        blockedStatus: blockedStatus ?? this.blockedStatus,
      );

  @override
  String toString() => 'SessionOutcome(#$serial, $peerId, '
      '${orderId ?? 'device code'}, ${hadConnected ? 'ended' : 'failed'}, '
      '${reason.name}, ${failure.name})';
}

/// One session started from this window.
class _Track {
  _Track(this.peerId, this.orderId);

  final String peerId;
  final String? orderId;

  bool hadConnected = false;

  /// The first error since the session last connected; null while none.
  DateTime? failedAt;
  String type = '';
  String text = '';

  /// The reason found so far (checking while the order is being read).
  OutcomeReason reason = OutcomeReason.checking;
  MachineStatus? blockedStatus;

  /// Shown in the main window (the session was closed after an error).
  bool visible = false;
  int serial = 0;

  /// Bumped to make a lookup in flight drop its result.
  int lookup = 0;
  Timer? recheck;

  bool get failing => failedAt != null;

  void stopLookup() {
    lookup++;
    recheck?.cancel();
    recheck = null;
  }
}

/// Follows the sessions this window starts and decides what to show when
/// one could not connect or ended unexpectedly.
///
/// Rules (client/INTEGRATION.md, item 9):
/// 1. Only sessions started through [sessionStarted] are followed.
/// 2. An error starts finding the reason at once (for a machine): the order
///    is read; if its traffic is used up or its state no longer allows
///    connecting, that is the reason. If it still can connect and this
///    client switched acceleration on less than [kRelayRegistrationDelay]
///    before the failure, the Mac may not be registered yet. Otherwise the
///    order is read once more after [kExhaustedRecheckDelay] (the portal may
///    report exhausted traffic a minute or two late) before RustDesk's own
///    reason is taken. If the portal cannot be reached, that is said. A
///    rejected password needs no reading: the portal cannot know a password
///    changed on the Mac. A device-code session has no order: RustDesk's
///    reason is taken at once.
/// 3. A later "connected" (RustDesk reconnected on its own) forgets the
///    error.
/// 4. Nothing is shown until the session's tab is closed, and then only if
///    an error is pending: a session the customer closes while it works
///    shows nothing, and nothing is shown while RustDesk still retries in
///    the session window. Each closed session is shown once.
class SessionOutcomeController extends ChangeNotifier {
  SessionOutcomeController({required this.machines, Now? now})
      : _now = now ?? DateTime.now {
    _gen = session.generation;
    session.addListener(_onSession);
  }

  final MachinesController machines;
  final Now _now;

  SessionController get session => machines.session;

  final Map<String, _Track> _tracks = {};
  _Track? _shown;
  SessionOutcome? _current;
  int _serial = 0;
  late int _gen;
  bool _disposed = false;

  /// The outcome to show, or null.
  SessionOutcome? get current => _current;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _onSession() {
    if (session.generation == _gen && session.isSignedIn) return;
    _gen = session.generation;
    for (final t in _tracks.values) {
      t.stopLookup();
    }
    _tracks.clear();
    _shown?.stopLookup();
    _shown = null;
    if (_current != null) {
      _current = null;
      _notify();
    }
  }

  /// A session to [peerId] is about to be opened, for [orderId] (null: by
  /// device code). Replaces what was followed for that peer, and hides an
  /// outcome shown for it or for the same order.
  void sessionStarted(String peerId, {String? orderId}) {
    if (_disposed) return;
    _tracks.remove(peerId)?.stopLookup();
    _tracks[peerId] = _Track(peerId, orderId);
    final c = _current;
    if (c != null &&
        (c.peerId == peerId || (orderId != null && c.orderId == orderId))) {
      dismiss();
    }
  }

  /// Takes a report from a session window. True when it made an outcome
  /// visible: the host then brings the main window to the front.
  bool handle(SessionEvent e) {
    if (_disposed) return false;
    final t = _tracks[e.peerId];
    if (t == null) return false;
    switch (e.kind) {
      case SessionEventKind.connected:
        t.hadConnected = true;
        t.failedAt = null;
        t.stopLookup();
        t.reason = OutcomeReason.checking;
        t.blockedStatus = null;
        return false;
      case SessionEventKind.error:
        if (e.connected) t.hadConnected = true;
        t.type = e.type;
        t.text = e.text;
        if (!t.failing) {
          t.failedAt = _now();
          _startLookup(t);
        }
        return false;
      case SessionEventKind.closed:
        _tracks.remove(e.peerId);
        if (!t.failing) {
          // Closed while working (or before any error): the customer's
          // choice. Nothing to show.
          t.stopLookup();
          return false;
        }
        if (e.connected) t.hadConnected = true;
        _shown?.stopLookup();
        t.visible = true;
        t.serial = ++_serial;
        _shown = t;
        _current = _outcomeOf(t);
        _notify();
        return true;
    }
  }

  /// Hides the outcome shown (and stops finding its reason).
  void dismiss() {
    _shown?.stopLookup();
    _shown = null;
    if (_current == null) return;
    _current = null;
    _notify();
  }

  SessionOutcome _outcomeOf(_Track t) => SessionOutcome(
        serial: t.serial,
        peerId: t.peerId,
        orderId: t.orderId,
        hadConnected: t.hadConnected,
        reason: t.reason,
        failure: upstreamFailureOf(t.type, t.text),
        upstreamText: t.text,
        blockedStatus: t.blockedStatus,
      );

  void _conclude(_Track t, OutcomeReason reason, {MachineStatus? status}) {
    t.stopLookup();
    t.reason = reason;
    t.blockedStatus = status;
    if (t.visible && identical(_shown, t)) {
      _current = _current?._copy(reason: reason, blockedStatus: status);
      _notify();
    }
  }

  void _startLookup(_Track t) {
    t.stopLookup();
    t.reason = OutcomeReason.checking;
    t.blockedStatus = null;
    final orderId = t.orderId;
    if (orderId == null) {
      // A device-code session: no order to read.
      _conclude(t, OutcomeReason.upstream);
      return;
    }
    if (upstreamFailureOf(t.type, t.text) == UpstreamFailure.wrongPassword) {
      _conclude(t, OutcomeReason.wrongPassword);
      return;
    }
    unawaited(_read(t, orderId, t.lookup, second: false));
  }

  Future<void> _read(_Track t, String orderId, int lookup,
      {required bool second}) async {
    final r = await machines.readOrder(orderId);
    if (_disposed || t.lookup != lookup) return;
    switch (r.status) {
      case OrderReadStatus.signedOut:
        // The session listener clears everything.
        t.stopLookup();
        return;
      case OrderReadStatus.gone:
        _conclude(t, OutcomeReason.orderGone);
        return;
      case OrderReadStatus.failed:
        _conclude(t, OutcomeReason.portalUnreachable);
        return;
      case OrderReadStatus.ok:
        break;
    }
    final view = machineViewOf(r.order!);
    if (view.status == MachineStatus.trafficExhausted) {
      _conclude(t, OutcomeReason.trafficExhausted);
      return;
    }
    if (!view.canConnect) {
      _conclude(t, OutcomeReason.orderBlocked, status: view.status);
      return;
    }
    if (!second) {
      final settled = machines.accelerationSettledOnAt(orderId);
      final failedAt = t.failedAt;
      if (settled != null &&
          failedAt != null &&
          failedAt.difference(settled) < kRelayRegistrationDelay) {
        _conclude(t, OutcomeReason.registering);
        return;
      }
      // Not exhausted (yet): the portal may report it a minute or two
      // late. Read once more before concluding.
      t.recheck = Timer(kExhaustedRecheckDelay, () {
        t.recheck = null;
        if (_disposed || t.lookup != lookup) return;
        unawaited(_read(t, orderId, lookup, second: true));
      });
      return;
    }
    _conclude(t, OutcomeReason.upstream);
  }

  @override
  void dispose() {
    _disposed = true;
    session.removeListener(_onSession);
    for (final t in _tracks.values) {
      t.stopLookup();
    }
    _shown?.stopLookup();
    super.dispose();
  }

  @override
  String toString() => 'SessionOutcomeController(${_tracks.length} followed, '
      'shown: $_current)';
}
