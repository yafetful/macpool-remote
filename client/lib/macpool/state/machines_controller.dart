// The machine list with the account summary and the payment options, and
// the acceleration switch: the portal's client API document, sections 1
// (intervals), 5 (item 7) and 7.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/macpool/api/api.dart';

import 'app_storage.dart';
import 'session_controller.dart';

enum MachineListStatus {
  /// Signed out: nothing to show.
  idle,

  /// Signed in, nothing to show yet, the first load is under way.
  loading,

  /// There is a list to show (possibly empty, possibly stale: see
  /// [MachinesController.isStale]).
  ready,

  /// Nothing to show, and the first load failed: see
  /// [MachinesController.lastFailure]. Retrying with backoff.
  failed,
}

/// One order of the list with what the client may do with it.
@immutable
class MachineEntry {
  MachineEntry(this.order) : view = machineViewOf(order);

  final Order order;

  /// From the API layer's [machineViewOf]; the UI does not re-derive it.
  final MachineView view;

  String get id => order.id;

  /// Not `pending_payment` and not ended: belongs in the main list.
  bool get isCurrent =>
      view.status != MachineStatus.notAMachine &&
      view.status != MachineStatus.history;

  @override
  String toString() => 'MachineEntry($id, ${view.status.name})';
}

enum AccelerationPhase {
  /// `POST /api/orders/{id}/rd-hub` is in flight.
  requesting,

  /// Accepted; reading the order every [kRdHubSettlePollInterval] until
  /// `rd_hub.on` is the position asked for and `rd_hub.settled` is true.
  waiting,

  /// The order read back has `rd_hub.on` equal to the position asked for
  /// and `rd_hub.settled` true.
  settled,

  /// The order read back has `rd_hub.on` different from the position asked
  /// for: it was changed elsewhere meanwhile (support, or the customer on
  /// the web). Not a success; waiting stopped and the list shows the order
  /// as read.
  changedElsewhere,

  /// Not settled within [kRdHubSettleTimeout]. The portal keeps retrying on
  /// its own; the list shows the state as it goes on.
  timedOut,

  /// The switch was refused or could not be sent: see
  /// [AccelerationProgress.error].
  failed,
}

/// Why switching acceleration failed. The documented error codes of
/// `POST /api/orders/{id}/rd-hub`, plus the kinds of failure without one.
enum AccelerationError {
  /// 409 `rd_hub_already_on`.
  alreadyOn,

  /// 409 `rd_hub_not_on`.
  notOn,

  /// 409 `rd_hub_unavailable`.
  unavailable,

  /// 409 `machine_not_in_service`.
  machineNotInService,

  /// 409 `order_on_hold`.
  orderOnHold,

  /// 409 `order_ending`.
  orderEnding,

  /// 409 `order_moving`.
  orderMoving,

  /// 403 `account_suspended`.
  accountSuspended,

  /// 404 `no_such_order` (also while polling).
  noSuchOrder,

  /// An error code not documented for this call: generic text.
  otherCode,

  /// Could not reach the portal.
  network,

  /// 502/503/504 without a code.
  serviceUnavailable,

  /// An answer the client cannot read.
  unexpected,

  /// 401 `not_signed_in`: the session has been signed out.
  signedOut,
}

/// Maps a failed `POST /api/orders/{id}/rd-hub` to [AccelerationError].
AccelerationError accelerationErrorOf(MacPoolApiException e) {
  switch (e.kind) {
    case ApiFailureKind.signedOut:
      return AccelerationError.signedOut;
    case ApiFailureKind.network:
      return AccelerationError.network;
    case ApiFailureKind.serviceUnavailable:
      return AccelerationError.serviceUnavailable;
    case ApiFailureKind.unexpected:
      return AccelerationError.unexpected;
    case ApiFailureKind.rejected:
      break;
  }
  return switch (e.code) {
    ApiErrorCode.rdHubAlreadyOn => AccelerationError.alreadyOn,
    ApiErrorCode.rdHubNotOn => AccelerationError.notOn,
    ApiErrorCode.rdHubUnavailable => AccelerationError.unavailable,
    ApiErrorCode.machineNotInService => AccelerationError.machineNotInService,
    ApiErrorCode.orderOnHold => AccelerationError.orderOnHold,
    ApiErrorCode.orderEnding => AccelerationError.orderEnding,
    ApiErrorCode.orderMoving => AccelerationError.orderMoving,
    ApiErrorCode.accountSuspended => AccelerationError.accountSuspended,
    ApiErrorCode.noSuchOrder => AccelerationError.noSuchOrder,
    _ => AccelerationError.otherCode,
  };
}

/// Progress of an acceleration switch for one order.
@immutable
class AccelerationProgress {
  const AccelerationProgress({
    required this.targetOn,
    required this.phase,
    required this.startedAt,
    this.deadline,
    this.error,
    this.exception,
    this.lastPollError,
  });

  /// The switch position asked for.
  final bool targetOn;
  final AccelerationPhase phase;
  final DateTime startedAt;

  /// When waiting gives up ([AccelerationPhase.waiting] and after).
  final DateTime? deadline;

  /// Set in [AccelerationPhase.failed].
  final AccelerationError? error;
  final MacPoolApiException? exception;

  /// The last read of the order failed (network etc.); waiting goes on.
  final MacPoolApiException? lastPollError;

  bool get inProgress =>
      phase == AccelerationPhase.requesting ||
      phase == AccelerationPhase.waiting;

  AccelerationProgress _copy({
    AccelerationPhase? phase,
    DateTime? deadline,
    AccelerationError? error,
    MacPoolApiException? exception,
    MacPoolApiException? lastPollError,
    bool clearLastPollError = false,
  }) =>
      AccelerationProgress(
        targetOn: targetOn,
        phase: phase ?? this.phase,
        startedAt: startedAt,
        deadline: deadline ?? this.deadline,
        error: error ?? this.error,
        exception: exception ?? this.exception,
        lastPollError: clearLastPollError
            ? null
            : (lastPollError ?? this.lastPollError),
      );

  @override
  String toString() => 'AccelerationProgress(on: $targetOn, ${phase.name}'
      '${error == null ? '' : ', ${error!.name}'})';
}

enum AccelerationOutcome {
  settled,

  /// See [AccelerationPhase.changedElsewhere].
  changedElsewhere,
  timedOut,
  failed,

  /// A switch for this order is already in progress; nothing was sent.
  busy,

  /// Signed out or disposed while waiting.
  cancelled,
}

/// What [MachinesController.setAcceleration] ended with.
@immutable
class AccelerationResult {
  const AccelerationResult(this.outcome, {this.error, this.exception});

  final AccelerationOutcome outcome;
  final AccelerationError? error;
  final MacPoolApiException? exception;

  @override
  String toString() => 'AccelerationResult(${outcome.name}'
      '${error == null ? '' : ', ${error!.name}'})';
}

class _Switch {
  _Switch(this.gen, this.completer);
  final int gen;
  final Completer<AccelerationResult> completer;
  Timer? pollTimer;
  Timer? timeoutTimer;
  bool polling = false;

  void stop() {
    pollTimer?.cancel();
    timeoutTimer?.cancel();
    pollTimer = null;
    timeoutTimer = null;
  }
}

/// What [MachinesController.readOrder] found.
enum OrderReadStatus {
  /// The order was read; the list shows it as read.
  ok,

  /// 404 `no_such_order`: the order is no longer in this account. The list
  /// is read again.
  gone,

  /// The portal could not be reached or gave another error: see
  /// [OrderRead.error].
  failed,

  /// Signed out (401 `not_signed_in`, or meanwhile); nothing to show.
  signedOut,
}

/// The result of [MachinesController.readOrder].
@immutable
class OrderRead {
  const OrderRead._(this.status, {this.order, this.error});
  const OrderRead.ok(Order order) : this._(OrderReadStatus.ok, order: order);
  const OrderRead.gone(MacPoolApiException error)
      : this._(OrderReadStatus.gone, error: error);
  const OrderRead.failed(MacPoolApiException error)
      : this._(OrderReadStatus.failed, error: error);
  const OrderRead.signedOut() : this._(OrderReadStatus.signedOut);

  final OrderReadStatus status;

  /// Set when [status] is [OrderReadStatus.ok].
  final Order? order;
  final MacPoolApiException? error;

  @override
  String toString() => 'OrderRead(${status.name}'
      '${order == null ? '' : ', ${order!.id}'})';
}

/// The machine list, refreshed with the account summary and the payment
/// options, and the acceleration switch per order.
///
/// While [active] (the window is in the foreground) and signed in, the list
/// is read every [kOrdersPollInterval], at once when [active] turns true
/// and on [refresh]. A failed read keeps the previous list, marks it stale
/// and retries with backoff ([kRetryInitial] doubling up to the normal
/// interval). The list is never cleared and the session never signed out
/// because of a network failure; only 401 `not_signed_in` signs out (via
/// [SessionController.handleSignedOut]).
///
/// The last successful list is cached (its connection details in the
/// secret store only) and shown, marked stale, at the next start.
class MachinesController extends ChangeNotifier {
  MachinesController({
    required this.api,
    required this.session,
    required this.storage,
    bool active = true,
    Now? now,
  })  : _active = active,
        _now = now ?? DateTime.now {
    _gen = session.generation;
    session.addListener(_onSession);
    _onSession();
  }

  /// First retry after a failed refresh.
  static const kRetryInitial = Duration(seconds: 5);

  final MacPoolApi api;
  final SessionController session;
  final MacPoolStorage storage;
  final Now _now;

  bool _disposed = false;
  late int _gen;
  bool _cacheRequested = false;
  bool _initialRefreshDone = false;
  bool _haveFresh = false;

  bool _active;
  bool get active => _active;

  List<MachineEntry>? _entries;
  MachineListStatus _status = MachineListStatus.idle;
  MachineListStatus get status => _status;

  bool _stale = false;

  /// The list shown is not from the last read: it comes from the cache, or
  /// the last refresh failed. See [lastSuccessAt] and [lastFailure].
  bool get isStale => _stale;

  DateTime? _lastSuccessAt;

  /// When the list shown was read from the portal (also for a cached list).
  DateTime? get lastSuccessAt => _lastSuccessAt;

  MacPoolApiException? _lastFailure;

  /// Why the last refresh failed; null after a successful one. The UI picks
  /// its text from [MacPoolApiException.kind].
  MacPoolApiException? get lastFailure => _lastFailure;

  int _failures = 0;

  /// Failed refreshes in a row.
  int get consecutiveFailures => _failures;

  Future<void>? _inFlight;
  bool get refreshing => _inFlight != null;

  Timer? _timer;

  PaymentOptions? _paymentOptions;

  /// From `GET /api/plans`, refreshed with the list. Null until read; then
  /// offer no way to buy.
  PaymentOptions? get paymentOptions => _paymentOptions;

  final Map<String, AccelerationProgress> _progress = {};
  final Map<String, _Switch> _switches = {};

  /// When a switch to "on" made by this client last settled, per order.
  /// Not cleared by [dismissAcceleration].
  final Map<String, DateTime> _settledOnAt = {};

  /// All orders, newest first, as the portal sent them.
  List<MachineEntry> get entries => List.unmodifiable(_entries ?? const []);

  /// Orders for the main list: not `pending_payment`, not ended.
  List<MachineEntry> get current =>
      List.unmodifiable((_entries ?? const []).where((e) => e.isCurrent));

  /// Ended, cancelled and refund-pending orders.
  List<MachineEntry> get history => List.unmodifiable((_entries ?? const [])
      .where((e) => e.view.status == MachineStatus.history));

  MachineEntry? entry(String orderId) {
    for (final e in _entries ?? const <MachineEntry>[]) {
      if (e.id == orderId) return e;
    }
    return null;
  }

  /// Payment methods to offer for [entry]'s traffic packs; empty when
  /// payment options were never read or ordering is closed.
  List<PaymentMethod> paymentMethodsForEntry(MachineEntry entry) {
    final options = _paymentOptions;
    if (options == null) return const [];
    return paymentMethodsFor(options,
        packCurrency: entry.order.rdHub?.currency);
  }

  /// The acceleration switch of [orderId] in progress or last finished.
  AccelerationProgress? acceleration(String orderId) => _progress[orderId];

  /// When a switch of [orderId] to "on" that this client made settled
  /// (`rd_hub.on` and `rd_hub.settled` read back), or null. The Mac may need
  /// another [kRelayRegistrationDelay] after that before it can be reached
  /// (document section 7.3, note 1). Kept until sign-out, also after the
  /// progress note is dismissed.
  DateTime? accelerationSettledOnAt(String orderId) => _settledOnAt[orderId];

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // ---------------------------------------------------------------------
  // Session changes

  void _onSession() {
    if (_disposed) return;
    if (session.generation != _gen) {
      _gen = session.generation;
      _reset();
    }
    if (!session.isSignedIn) {
      if (_status != MachineListStatus.idle) {
        _reset();
      }
      return;
    }
    if (!_cacheRequested) {
      _cacheRequested = true;
      if (_entries == null) _status = MachineListStatus.loading;
      unawaited(_loadCache(_gen));
    }
    if (!session.verifying && !_initialRefreshDone && _active) {
      _initialRefreshDone = true;
      unawaited(refresh());
    }
  }

  void _reset() {
    _timer?.cancel();
    _timer = null;
    for (final s in _switches.values) {
      s.stop();
      if (!s.completer.isCompleted) {
        s.completer
            .complete(const AccelerationResult(AccelerationOutcome.cancelled));
      }
    }
    _switches.clear();
    _progress.clear();
    _settledOnAt.clear();
    _entries = null;
    _paymentOptions = null;
    _status = MachineListStatus.idle;
    _stale = false;
    _lastSuccessAt = null;
    _lastFailure = null;
    _failures = 0;
    _inFlight = null;
    _cacheRequested = false;
    _initialRefreshDone = false;
    _haveFresh = false;
    _notify();
  }

  Future<void> _loadCache(int gen) async {
    final cached = await storage.readMachines();
    if (_disposed || gen != session.generation || _haveFresh) return;
    if (cached == null) return;
    _entries = [for (final o in cached.orders) MachineEntry(o)];
    _lastSuccessAt = cached.savedAt;
    _stale = true;
    _status = MachineListStatus.ready;
    _notify();
  }

  // ---------------------------------------------------------------------
  // Refresh

  /// Whether the window is in the foreground. Turning true refreshes at
  /// once; turning false stops the periodic refresh.
  void setActive(bool active) {
    if (_active == active) return;
    _active = active;
    if (!active) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (session.isSignedIn && !session.verifying) {
      _initialRefreshDone = true;
      unawaited(refresh());
    }
  }

  /// Reads the list, the account summary and the payment options now.
  /// Joins a refresh already in flight. Does nothing while signed out.
  Future<void> refresh() {
    if (_disposed || !session.isSignedIn) return Future.value();
    final inFlight = _inFlight;
    if (inFlight != null) return inFlight;
    _timer?.cancel();
    _timer = null;
    final gen = session.generation;
    final f = _refresh(gen);
    _inFlight = f;
    _notify();
    return f;
  }

  Future<_Result<T>> _try<T>(Future<T> Function() call) async {
    try {
      return _Result.ok(await call());
    } on MacPoolApiException catch (e) {
      return _Result.failed(e);
    } on StateError {
      // No token: signed out meanwhile.
      return _Result.aborted();
    }
  }

  Future<void> _refresh(int gen) async {
    final results = await Future.wait<_Result<Object?>>([
      _try(api.getOrders),
      _try(api.getMe),
      _try(api.getPaymentOptions),
    ]);
    if (_disposed || gen != session.generation) return;
    _inFlight = null;

    final orders = results[0];
    final me = results[1];
    final plans = results[2];
    if (results.any((r) => r.error?.kind == ApiFailureKind.signedOut)) {
      await session.handleSignedOut(generation: gen);
      return;
    }
    if (results.any((r) => r.aborted)) {
      _notify();
      return;
    }

    final now = _now();
    Duration next;
    if (orders.error == null) {
      final list = orders.value as List<Order>;
      _entries = [for (final o in list) MachineEntry(o)];
      _haveFresh = true;
      _stale = false;
      _lastSuccessAt = now;
      _lastFailure = null;
      _failures = 0;
      _status = MachineListStatus.ready;
      unawaited(storage.writeMachines(gen, list, now));
      next = kOrdersPollInterval;
    } else {
      final e = orders.error!;
      _lastFailure = e;
      _failures++;
      if (_entries == null) {
        _status = MachineListStatus.failed;
      } else {
        _stale = true;
      }
      next = retryDelay(_failures, e.retryAfter);
    }

    if (plans.error == null) {
      _paymentOptions = plans.value as PaymentOptions;
    }
    if (me.error == null) {
      session.accountRefreshed(me.value as Account, generation: gen);
    } else {
      await session.accountRefreshFailed(me.error!, generation: gen);
      if (gen != session.generation) return;
    }

    _schedule(next);
    _notify();
  }

  /// Delay before the [failures]-th retry in a row: [kRetryInitial]
  /// doubling, capped at [kOrdersPollInterval]; never shorter than a
  /// `retry_after` the portal sent.
  static Duration retryDelay(int failures, [Duration? retryAfter]) {
    final n = math.max(1, failures);
    final factor = math.pow(2, math.min(n - 1, 20)).toInt();
    var d = kRetryInitial * factor;
    if (d > kOrdersPollInterval) d = kOrdersPollInterval;
    if (retryAfter != null && retryAfter > d) d = retryAfter;
    return d;
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = null;
    if (!_active || !session.isSignedIn || _disposed) return;
    _timer = Timer(delay, () {
      _timer = null;
      unawaited(refresh());
    });
  }

  void _replaceOrder(Order order) {
    final list = _entries;
    if (list == null) return;
    final i = list.indexWhere((e) => e.id == order.id);
    if (i < 0) return;
    _entries = List.of(list)..[i] = MachineEntry(order);
  }

  /// Reads one order now (`GET /api/orders/{id}`) and shows it in the list
  /// as read, e.g. to find out why a connection failed. 401 signs out;
  /// 404 `no_such_order` reads the list again. Other failures leave the
  /// list as it is.
  Future<OrderRead> readOrder(String orderId) async {
    if (_disposed || !session.isSignedIn) return const OrderRead.signedOut();
    final gen = session.generation;
    final Order order;
    try {
      order = await api.getOrder(orderId);
    } on MacPoolApiException catch (e) {
      if (_disposed || gen != session.generation) {
        return const OrderRead.signedOut();
      }
      if (e.kind == ApiFailureKind.signedOut) {
        await session.handleSignedOut(generation: gen);
        return const OrderRead.signedOut();
      }
      if (e.kind == ApiFailureKind.rejected &&
          e.code == ApiErrorCode.noSuchOrder) {
        unawaited(refresh());
        return OrderRead.gone(e);
      }
      return OrderRead.failed(e);
    } on StateError {
      // No token: signed out meanwhile.
      return const OrderRead.signedOut();
    }
    if (_disposed || gen != session.generation) {
      return const OrderRead.signedOut();
    }
    _replaceOrder(order);
    _notify();
    return OrderRead.ok(order);
  }

  // ---------------------------------------------------------------------
  // Acceleration

  /// Switches acceleration of [orderId] on or off, then reads the order
  /// every [kRdHubSettlePollInterval] until `rd_hub.on` equals [on] and
  /// `rd_hub.settled` is true, for at most [kRdHubSettleTimeout]. If a read
  /// has `rd_hub.on` different from [on], waiting stops with
  /// [AccelerationOutcome.changedElsewhere] (document section 7.4, item 2).
  /// Progress is in [acceleration]. Switching
  /// restarts RustDesk on the Mac and drops a running session: the UI must
  /// warn before calling this.
  Future<AccelerationResult> setAcceleration(String orderId, bool on) async {
    if (_disposed || !session.isSignedIn) {
      return const AccelerationResult(AccelerationOutcome.cancelled);
    }
    if (_progress[orderId]?.inProgress ?? false) {
      return const AccelerationResult(AccelerationOutcome.busy);
    }
    final gen = session.generation;
    final sw = _Switch(gen, Completer<AccelerationResult>());
    _switches[orderId] = sw;
    _progress[orderId] = AccelerationProgress(
        targetOn: on,
        phase: AccelerationPhase.requesting,
        startedAt: _now());
    _notify();

    try {
      await api.setRdHub(orderId, on: on);
    } on MacPoolApiException catch (e) {
      if (!_switchCurrent(orderId, sw)) return sw.completer.future;
      final error = accelerationErrorOf(e);
      _finishSwitch(orderId, sw,
          phase: AccelerationPhase.failed, error: error, exception: e);
      if (error == AccelerationError.signedOut) {
        await session.handleSignedOut(generation: gen);
      } else if (e.kind == ApiFailureKind.rejected) {
        // The list no longer matches the portal: read it again.
        unawaited(refresh());
      }
      return sw.completer.future;
    } on StateError {
      if (_switchCurrent(orderId, sw)) {
        _finishSwitch(orderId, sw, phase: AccelerationPhase.failed,
            error: AccelerationError.signedOut);
      }
      return sw.completer.future;
    }
    if (!_switchCurrent(orderId, sw)) return sw.completer.future;

    _progress[orderId] = _progress[orderId]!._copy(
        phase: AccelerationPhase.waiting,
        deadline: _now().add(kRdHubSettleTimeout));
    sw.timeoutTimer = Timer(kRdHubSettleTimeout, () {
      if (!_switchCurrent(orderId, sw)) return;
      _finishSwitch(orderId, sw, phase: AccelerationPhase.timedOut);
    });
    _schedulePoll(orderId, sw);
    _notify();
    return sw.completer.future;
  }

  /// Forgets a finished switch (e.g. when the UI dismisses its message).
  /// Does nothing while one is in progress.
  void dismissAcceleration(String orderId) {
    final p = _progress[orderId];
    if (p == null || p.inProgress) return;
    _progress.remove(orderId);
    _notify();
  }

  bool _switchCurrent(String orderId, _Switch sw) =>
      !_disposed &&
      identical(_switches[orderId], sw) &&
      sw.gen == session.generation &&
      !sw.completer.isCompleted;

  void _schedulePoll(String orderId, _Switch sw) {
    sw.pollTimer?.cancel();
    sw.pollTimer = Timer(kRdHubSettlePollInterval, () {
      sw.pollTimer = null;
      unawaited(_pollSwitch(orderId, sw));
    });
  }

  Future<void> _pollSwitch(String orderId, _Switch sw) async {
    if (!_switchCurrent(orderId, sw) || sw.polling) return;
    sw.polling = true;
    final Order order;
    try {
      order = await api.getOrder(orderId);
    } on MacPoolApiException catch (e) {
      sw.polling = false;
      if (!_switchCurrent(orderId, sw)) return;
      if (e.kind == ApiFailureKind.signedOut) {
        _finishSwitch(orderId, sw,
            phase: AccelerationPhase.failed,
            error: AccelerationError.signedOut,
            exception: e);
        await session.handleSignedOut(generation: sw.gen);
        return;
      }
      if (e.kind == ApiFailureKind.rejected &&
          e.code == ApiErrorCode.noSuchOrder) {
        _finishSwitch(orderId, sw,
            phase: AccelerationPhase.failed,
            error: AccelerationError.noSuchOrder,
            exception: e);
        unawaited(refresh());
        return;
      }
      // Anything else: keep waiting until the timeout.
      _progress[orderId] = _progress[orderId]!._copy(lastPollError: e);
      _schedulePoll(orderId, sw);
      _notify();
      return;
    } on StateError {
      sw.polling = false;
      return;
    }
    sw.polling = false;
    if (!_switchCurrent(orderId, sw)) return;
    _replaceOrder(order);
    final hub = order.rdHub;
    final target = _progress[orderId]!.targetOn;
    // Right after the 202 the order already has the new `on`, with
    // `settled` computed for it; a different `on` means it was changed
    // elsewhere meanwhile. Without `rd_hub`, keep waiting.
    if (hub != null && hub.on != target) {
      _finishSwitch(orderId, sw, phase: AccelerationPhase.changedElsewhere);
      return;
    }
    if (hub != null && hub.settled) {
      _finishSwitch(orderId, sw, phase: AccelerationPhase.settled);
      return;
    }
    _progress[orderId] =
        _progress[orderId]!._copy(clearLastPollError: true);
    _schedulePoll(orderId, sw);
    _notify();
  }

  void _finishSwitch(
    String orderId,
    _Switch sw, {
    required AccelerationPhase phase,
    AccelerationError? error,
    MacPoolApiException? exception,
  }) {
    sw.stop();
    if (phase == AccelerationPhase.settled && _progress[orderId]!.targetOn) {
      _settledOnAt[orderId] = _now();
    }
    _progress[orderId] = _progress[orderId]!._copy(
        phase: phase,
        error: error,
        exception: exception,
        clearLastPollError: phase != AccelerationPhase.timedOut);
    final outcome = switch (phase) {
      AccelerationPhase.settled => AccelerationOutcome.settled,
      AccelerationPhase.changedElsewhere =>
        AccelerationOutcome.changedElsewhere,
      AccelerationPhase.timedOut => AccelerationOutcome.timedOut,
      _ => AccelerationOutcome.failed,
    };
    sw.completer.complete(
        AccelerationResult(outcome, error: error, exception: exception));
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    session.removeListener(_onSession);
    _timer?.cancel();
    for (final s in _switches.values) {
      s.stop();
      if (!s.completer.isCompleted) {
        s.completer
            .complete(const AccelerationResult(AccelerationOutcome.cancelled));
      }
    }
    super.dispose();
  }

  @override
  String toString() => 'MachinesController(${_status.name}, '
      '${_entries?.length ?? 0} entries, stale: $_stale)';
}

class _Result<T> {
  _Result.ok(T this.value)
      : error = null,
        aborted = false;
  _Result.failed(MacPoolApiException this.error)
      : value = null,
        aborted = false;
  _Result.aborted()
      : value = null,
        error = null,
        aborted = true;

  final T? value;
  final MacPoolApiException? error;
  final bool aborted;
}
