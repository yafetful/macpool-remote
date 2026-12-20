// Buying traffic packs: the portal's client API document, sections 1
// (intervals), 5, 7.3 and 7.4.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/macpool/api/api.dart';

import 'machines_controller.dart';
import 'session_controller.dart';

/// Why traffic cannot be bought for an order right now. Checked in this
/// order; the first that applies is reported.
enum PackOfferBlock {
  /// The order is not in the machine list.
  noSuchOrder,

  /// The order has no machine (not `active` or `grace`).
  notAMachine,

  /// Support is moving the order: no action is possible meanwhile.
  orderMoving,

  /// The order is on hold.
  orderOnHold,

  /// `rd_hub` is null or not available: this site has no acceleration.
  noAcceleration,

  /// Acceleration is off: switch it on first.
  accelerationOff,

  /// `GET /api/plans` has not been read yet.
  paymentOptionsUnknown,

  /// `ordering_open` is false: show no way to buy at all.
  paymentsClosed,

  /// In the grace period and no packs on sale: renew first.
  inGrace,

  /// `rd_hub.packs` is empty: nothing on sale now.
  noPacks,
}

/// One traffic pack as offered for an order.
@immutable
class PackChoice {
  const PackChoice({
    required this.gb,
    required this.cents,
    required this.currency,
    this.alipayEstimateCents,
    this.alipayCurrency,
  });

  final int gb;

  /// Price in minor units of [currency].
  final int cents;
  final String currency;

  /// Only when Alipay is offered: the estimated charge in minor units of
  /// [alipayCurrency] (from [estimateAlipayCents]). Always an estimate:
  /// label it "approx."; the exact amount is
  /// [PurchaseProgress.chargeAmountCents] once the payment exists.
  final int? alipayEstimateCents;
  final String? alipayCurrency;

  @override
  String toString() => 'PackChoice($gb GB, $cents $currency)';
}

/// What can be bought for one order, and with what.
@immutable
class PackOffer {
  const PackOffer({
    required this.orderId,
    required this.packs,
    required this.methods,
    required this.block,
    required this.recommended,
    this.currency,
  });

  final String orderId;

  /// The packs on sale, smallest first. Empty when [block] is set.
  final List<PackChoice> packs;

  /// The payment methods to offer, in display order. Empty when [block] is
  /// set.
  final List<PaymentMethod> methods;

  /// Why nothing can be bought now; null when [canBuy].
  final PackOfferBlock? block;

  /// [MachineView.offerPacks]: the traffic is used up and packs are on sale,
  /// so buying belongs at the top of the machine card.
  final bool recommended;

  /// `rd_hub.currency`.
  final String? currency;

  bool get canBuy => block == null;

  PackChoice? pack(int gb) {
    for (final p in packs) {
      if (p.gb == gb) return p;
    }
    return null;
  }

  @override
  String toString() => 'PackOffer($orderId, ${block?.name ?? 'can buy'}, '
      '${packs.length} packs, ${methods.map((m) => m.name).join('/')})';
}

enum PurchasePhase {
  /// `POST /api/orders/{id}/rd-traffic` is in flight (after a quick check
  /// of the payment it replaces, if any).
  creating,

  /// The payment exists and is not paid yet: reading it every
  /// [kPaymentPollInterval] until [PurchaseProgress.deadline].
  waiting,

  /// Paid; the traffic has been added. The machine list is read again.
  confirmed,

  /// The payment failed or expired ([PurchaseProgress.error] is null), or
  /// it no longer exists ([PurchaseError.noSuchPayment]): offer to buy
  /// again.
  failed,

  /// Still not paid after [kPaymentPollTimeout]. The payment is read again
  /// with every machine list read, and at once on
  /// [TrafficPurchaseController.checkNow]; "continue paying" starts a new
  /// waiting period.
  timedOut,

  /// Creating the payment was refused or could not be sent: see
  /// [PurchaseProgress.error].
  rejected,
}

/// Why a purchase was refused or ended. The documented error codes of
/// `POST /api/orders/{id}/rd-traffic` and `GET /api/payments/{id}`, plus
/// the kinds of failure without one.
enum PurchaseError {
  /// 409 `rd_pack_not_for_sale`: the list is read again.
  packNotForSale,

  /// 409 `rd_hub_not_on`: switch acceleration on first.
  rdHubNotOn,

  /// 409 `order_in_grace`: renew first.
  orderInGrace,

  /// 409 `payment_method_unavailable`: this method cannot be used now.
  paymentMethodUnavailable,

  /// 409 `rd_hub_unavailable`.
  rdHubUnavailable,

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

  /// 502 `payment_provider_error`: the checkout page could not be created;
  /// may be retried.
  paymentProviderError,

  /// 503 `payments_unavailable`: no payments possible now.
  paymentsUnavailable,

  /// 404 `no_such_order`.
  noSuchOrder,

  /// 404 `no_such_payment`, while waiting.
  noSuchPayment,

  /// An error code not documented for this call: generic text.
  otherCode,

  /// Could not reach the portal. The payment may or may not have been
  /// created: an unpaid one shows up as the order's `pending_payment`.
  network,

  /// 502/503/504 without a code.
  serviceUnavailable,

  /// An answer the client cannot read.
  unexpected,

  /// 401 `not_signed_in`: the session has been signed out.
  signedOut,

  /// Not sent: the pack or the method is not offered for this order now
  /// (see [TrafficPurchaseController.offerFor]).
  notOffered,
}

/// Maps a failed purchase call to [PurchaseError].
PurchaseError purchaseErrorOf(MacPoolApiException e) {
  switch (e.kind) {
    case ApiFailureKind.signedOut:
      return PurchaseError.signedOut;
    case ApiFailureKind.network:
      return PurchaseError.network;
    case ApiFailureKind.serviceUnavailable:
      return PurchaseError.serviceUnavailable;
    case ApiFailureKind.unexpected:
      return PurchaseError.unexpected;
    case ApiFailureKind.rejected:
      break;
  }
  return switch (e.code) {
    ApiErrorCode.rdPackNotForSale => PurchaseError.packNotForSale,
    ApiErrorCode.rdHubNotOn => PurchaseError.rdHubNotOn,
    ApiErrorCode.orderInGrace => PurchaseError.orderInGrace,
    ApiErrorCode.paymentMethodUnavailable =>
      PurchaseError.paymentMethodUnavailable,
    ApiErrorCode.rdHubUnavailable => PurchaseError.rdHubUnavailable,
    ApiErrorCode.machineNotInService => PurchaseError.machineNotInService,
    ApiErrorCode.orderOnHold => PurchaseError.orderOnHold,
    ApiErrorCode.orderEnding => PurchaseError.orderEnding,
    ApiErrorCode.orderMoving => PurchaseError.orderMoving,
    ApiErrorCode.accountSuspended => PurchaseError.accountSuspended,
    ApiErrorCode.paymentProviderError => PurchaseError.paymentProviderError,
    ApiErrorCode.paymentsUnavailable => PurchaseError.paymentsUnavailable,
    ApiErrorCode.noSuchOrder => PurchaseError.noSuchOrder,
    ApiErrorCode.noSuchPayment => PurchaseError.noSuchPayment,
    _ => PurchaseError.otherCode,
  };
}

/// A purchase for one order: in progress, or the last one finished.
@immutable
class PurchaseProgress {
  const PurchaseProgress({
    required this.orderId,
    required this.phase,
    required this.startedAt,
    this.gb,
    this.method,
    this.resumed = false,
    this.machineWasCutOff = false,
    this.deadline,
    this.paymentId,
    this.paymentState,
    this.amountCents,
    this.currency,
    this.chargeAmountCents,
    this.chargeCurrency,
    this.rdBytes,
    this.url,
    this.openFailed = false,
    this.checking = false,
    this.lastCheckError,
    this.lastCheckedAt,
    this.confirmedAt,
    this.error,
    this.exception,
  });

  final String orderId;
  final PurchasePhase phase;
  final DateTime startedAt;

  /// The pack chosen; null for a resumed payment (see [rdBytes]).
  final int? gb;

  /// The method chosen, or as read from the payment; null for a resumed
  /// payment until it has been read.
  final PaymentMethod? method;

  /// Found again through the order's `pending_payment` rather than created
  /// here.
  final bool resumed;

  /// The machine's traffic was used up when the purchase started. After
  /// confirmation the relay lets it through again within
  /// [TrafficPurchaseController.kCutOffReleaseDelay] (document section 7.4,
  /// item 8): say so, but nothing waits for it.
  final bool machineWasCutOff;

  /// When fast polling ends ([PurchasePhase.waiting]).
  final DateTime? deadline;

  final String? paymentId;

  /// The payment's state as last read.
  final PaymentState? paymentState;

  /// Price in minor units of [currency].
  final int? amountCents;
  final String? currency;

  /// With Alipay: the exact amount charged, in minor units of
  /// [chargeCurrency]. Null otherwise, or until known.
  final int? chargeAmountCents;
  final String? chargeCurrency;

  /// Traffic bought, in bytes (from the payment or `pending_payment`).
  final int? rdBytes;

  /// The checkout page while the payment is pending. Shown so that the
  /// customer can copy it when the browser could not be opened.
  final String? url;

  /// The browser could not be opened: show [url].
  final bool openFailed;

  /// A read of the payment is in flight.
  final bool checking;

  /// The last read of the payment failed (network, portal unavailable, rate
  /// limited); waiting goes on. Null after a read that got an answer.
  final MacPoolApiException? lastCheckError;

  /// When the payment was last read successfully.
  final DateTime? lastCheckedAt;

  /// When [PurchasePhase.confirmed] was seen.
  final DateTime? confirmedAt;

  /// Set in [PurchasePhase.rejected], and in [PurchasePhase.failed] when it
  /// came from an error ([PurchaseError.noSuchPayment],
  /// [PurchaseError.signedOut]).
  final PurchaseError? error;
  final MacPoolApiException? exception;

  /// Creating or waiting (fast polling or after the timeout).
  bool get inProgress =>
      phase == PurchasePhase.creating ||
      phase == PurchasePhase.waiting ||
      phase == PurchasePhase.timedOut;

  PurchaseProgress _copy({
    PurchasePhase? phase,
    PaymentMethod? method,
    DateTime? deadline,
    String? paymentId,
    PaymentState? paymentState,
    int? amountCents,
    String? currency,
    int? chargeAmountCents,
    String? chargeCurrency,
    int? rdBytes,
    String? url,
    bool clearUrl = false,
    bool? openFailed,
    bool? checking,
    MacPoolApiException? lastCheckError,
    bool clearLastCheckError = false,
    DateTime? lastCheckedAt,
    DateTime? confirmedAt,
    PurchaseError? error,
    MacPoolApiException? exception,
  }) =>
      PurchaseProgress(
        orderId: orderId,
        phase: phase ?? this.phase,
        startedAt: startedAt,
        gb: gb,
        method: method ?? this.method,
        resumed: resumed,
        machineWasCutOff: machineWasCutOff,
        deadline: deadline ?? this.deadline,
        paymentId: paymentId ?? this.paymentId,
        paymentState: paymentState ?? this.paymentState,
        amountCents: amountCents ?? this.amountCents,
        currency: currency ?? this.currency,
        chargeAmountCents: chargeAmountCents ?? this.chargeAmountCents,
        chargeCurrency: chargeCurrency ?? this.chargeCurrency,
        rdBytes: rdBytes ?? this.rdBytes,
        url: clearUrl ? null : (url ?? this.url),
        openFailed: openFailed ?? this.openFailed,
        checking: checking ?? this.checking,
        lastCheckError: clearLastCheckError
            ? null
            : (lastCheckError ?? this.lastCheckError),
        lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
        confirmedAt: confirmedAt ?? this.confirmedAt,
        error: error ?? this.error,
        exception: exception ?? this.exception,
      );

  // The checkout URL is not written out.
  @override
  String toString() => 'PurchaseProgress($orderId, ${phase.name}'
      '${paymentId == null ? '' : ', payment: $paymentId'}'
      '${error == null ? '' : ', ${error!.name}'}'
      '${lastCheckError == null ? '' : ', last check failed'})';
}

enum PurchaseStartOutcome {
  /// The payment exists, its page was opened (see
  /// [PurchaseProgress.openFailed]) and the controller is waiting for it.
  waiting,

  /// Already paid: a payment being replaced turned out to be paid, or a
  /// resumed one was.
  confirmed,

  /// A resumed payment had failed or no longer exists.
  failed,

  /// Creating the payment was refused or could not be sent.
  rejected,

  /// Not sent: the pack or method is not offered for this order now.
  notOffered,

  /// A payment for this order is being created; nothing was sent.
  busy,

  /// [TrafficPurchaseController.resume]: the order has no unpaid traffic
  /// payment.
  nothingToResume,

  /// Signed out, disposed, or replaced by another call meanwhile.
  cancelled,
}

/// What [TrafficPurchaseController.buy] and
/// [TrafficPurchaseController.resume] ended with. The wait goes on in
/// [TrafficPurchaseController.purchase].
@immutable
class PurchaseStart {
  const PurchaseStart(this.outcome, {this.error, this.exception});

  final PurchaseStartOutcome outcome;
  final PurchaseError? error;
  final MacPoolApiException? exception;

  @override
  String toString() => 'PurchaseStart(${outcome.name}'
      '${error == null ? '' : ', ${error!.name}'})';
}

class _Flow {
  _Flow(this.gen);
  final int gen;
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

/// Buying traffic packs for the orders of the machine list.
///
/// A separate object from [MachinesController], which it reads (orders,
/// payment options) and asks to refresh; the list does not depend on it.
///
/// [buy] creates a payment, opens its checkout page in the system browser
/// and reads the payment every [kPaymentPollInterval] for at most
/// [kPaymentPollTimeout]; after that only with every machine list read.
/// Buying again for the same order (e.g. with another method) replaces the
/// unpaid payment: the portal marks the earlier one failed, and this
/// controller follows the new one without reporting the earlier one.
///
/// Read failures never end a wait and never sign out; only 401
/// `not_signed_in` does (via [SessionController.handleSignedOut]). The
/// portal has no call to cancel a payment: [cancel] only stops waiting
/// here. Amounts stay integer minor units with their currency.
class TrafficPurchaseController extends ChangeNotifier {
  TrafficPurchaseController({
    required this.api,
    required this.session,
    required this.machines,
    required this.openUrl,
    Now? now,
  }) : _now = now ?? DateTime.now {
    _gen = session.generation;
    _lastListAt = machines.lastSuccessAt;
    session.addListener(_onSession);
    machines.addListener(_onMachines);
  }

  /// The `purpose` of traffic-pack payments. Other unpaid payments of an
  /// order (e.g. made on the web) are not offered for resuming here.
  static const kTrafficPurpose = 'rd_traffic';

  /// "A machine that was cut off is let through again within a minute or
  /// two" after the traffic has been added (document section 7.4, item 8).
  static const kCutOffReleaseDelay = Duration(minutes: 2);

  final MacPoolApi api;
  final SessionController session;
  final MachinesController machines;
  final UrlOpener openUrl;
  final Now _now;

  bool _disposed = false;
  late int _gen;
  DateTime? _lastListAt;

  final Map<String, PurchaseProgress> _progress = {};
  final Map<String, _Flow> _flows = {};

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // ---------------------------------------------------------------------
  // What can be bought

  /// The packs, payment methods and Alipay estimates for [orderId], or why
  /// nothing can be bought now. Derived from the machine list and the
  /// payment options each time it is called.
  PackOffer offerFor(String orderId) {
    final entry = machines.entry(orderId);
    PackOffer blocked(PackOfferBlock b) =>
        PackOffer(
          orderId: orderId,
          packs: const [],
          methods: const [],
          block: b,
          recommended: false,
          currency: entry?.order.rdHub?.currency,
        );
    if (entry == null) return blocked(PackOfferBlock.noSuchOrder);
    final order = entry.order;
    if (!order.state.hasMachine) return blocked(PackOfferBlock.notAMachine);
    if (order.moving) return blocked(PackOfferBlock.orderMoving);
    if (order.onHold) return blocked(PackOfferBlock.orderOnHold);
    final hub = order.rdHub;
    if (hub == null || !hub.available) {
      return blocked(PackOfferBlock.noAcceleration);
    }
    if (!hub.on) return blocked(PackOfferBlock.accelerationOff);
    final options = machines.paymentOptions;
    if (options == null) return blocked(PackOfferBlock.paymentOptionsUnknown);
    final methods = paymentMethodsFor(options, packCurrency: hub.currency);
    if (methods.isEmpty) return blocked(PackOfferBlock.paymentsClosed);
    if (hub.packs.isEmpty) {
      return blocked(order.state == OrderState.grace
          ? PackOfferBlock.inGrace
          : PackOfferBlock.noPacks);
    }
    final alipay =
        methods.contains(PaymentMethod.alipay) ? options.alipay : null;
    return PackOffer(
      orderId: orderId,
      packs: List.unmodifiable([
        for (final p in hub.packs)
          PackChoice(
            gb: p.gb,
            cents: p.cents,
            currency: hub.currency ?? '',
            alipayEstimateCents:
                alipay == null ? null : estimateAlipayCents(p.cents, alipay),
            alipayCurrency: alipay?.currency,
          ),
      ]),
      methods: List.unmodifiable(methods),
      block: null,
      recommended: entry.view.offerPacks,
      currency: hub.currency,
    );
  }

  /// The order's unpaid traffic-pack payment (`pending_payment`, document
  /// section 5, item 5), to offer "continue paying" after a restart or
  /// when the customer comes back. Null when there is none, when its
  /// purpose is not a traffic pack, or when [purchase] already follows it.
  PendingPayment? pendingPurchase(String orderId) {
    final pending = machines.entry(orderId)?.order.pendingPayment;
    if (pending == null || pending.purpose != kTrafficPurpose) return null;
    final p = _progress[orderId];
    if (p != null && (p.inProgress || p.paymentId == pending.id)) return null;
    return pending;
  }

  /// The purchase of [orderId] in progress or last finished.
  PurchaseProgress? purchase(String orderId) => _progress[orderId];

  // ---------------------------------------------------------------------
  // Session and list changes

  void _onSession() {
    if (_disposed) return;
    if (session.generation != _gen || !session.isSignedIn) {
      _gen = session.generation;
      if (_progress.isNotEmpty || _flows.isNotEmpty) _reset();
    }
  }

  void _reset() {
    for (final f in _flows.values) {
      f.stop();
    }
    _flows.clear();
    _progress.clear();
    _notify();
  }

  /// After every successful machine list read, payments past their fast
  /// polling are read once.
  void _onMachines() {
    if (_disposed) return;
    final at = machines.lastSuccessAt;
    if (at == _lastListAt) return;
    _lastListAt = at;
    if (machines.isStale) return;
    for (final e in _progress.entries.toList()) {
      if (e.value.phase != PurchasePhase.timedOut) continue;
      final flow = _flows[e.key];
      if (flow != null) unawaited(_poll(e.key, flow));
    }
  }

  // ---------------------------------------------------------------------
  // Buying

  /// Buys the pack of [gb] for [orderId] with [method]: creates the
  /// payment, opens its page in the system browser and starts waiting.
  ///
  /// While an earlier payment of this order is still awaited, it is read
  /// once first: if it turns out to be paid, nothing new is created
  /// ([PurchaseStartOutcome.confirmed]). Otherwise the new payment replaces
  /// it and only the new one is followed.
  Future<PurchaseStart> buy(
    String orderId, {
    required int gb,
    required PaymentMethod method,
  }) async {
    if (_disposed || !session.isSignedIn) {
      return const PurchaseStart(PurchaseStartOutcome.cancelled);
    }
    final existing = _progress[orderId];
    if (existing?.phase == PurchasePhase.creating) {
      return const PurchaseStart(PurchaseStartOutcome.busy);
    }
    final offer = offerFor(orderId);
    final pack = offer.pack(gb);
    if (!offer.canBuy || pack == null || !offer.methods.contains(method)) {
      return const PurchaseStart(PurchaseStartOutcome.notOffered,
          error: PurchaseError.notOffered);
    }

    final replaced = existing != null &&
            (existing.phase == PurchasePhase.waiting ||
                existing.phase == PurchasePhase.timedOut)
        ? existing
        : null;
    _flows.remove(orderId)?.stop();
    final gen = session.generation;
    final flow = _Flow(gen);
    _flows[orderId] = flow;
    final cutOff =
        machines.entry(orderId)?.view.status == MachineStatus.trafficExhausted;
    _progress[orderId] = PurchaseProgress(
      orderId: orderId,
      phase: PurchasePhase.creating,
      startedAt: _now(),
      gb: gb,
      method: method,
      machineWasCutOff: cutOff,
      amountCents: pack.cents,
      currency: pack.currency,
    );
    _notify();

    final replacedId = replaced?.paymentId;
    if (replacedId != null) {
      // If the earlier payment has been paid meanwhile, it is not replaced
      // by a new one (only unpaid ones are): do not charge twice.
      try {
        final old = await api.getPayment(replacedId);
        if (!_current(orderId, flow)) {
          return const PurchaseStart(PurchaseStartOutcome.cancelled);
        }
        if (old.state == PaymentState.confirmed) {
          _progress[orderId] = replaced!;
          _confirm(orderId, flow, old);
          return const PurchaseStart(PurchaseStartOutcome.confirmed);
        }
      } on MacPoolApiException catch (e) {
        if (!_current(orderId, flow)) {
          return const PurchaseStart(PurchaseStartOutcome.cancelled);
        }
        if (e.kind == ApiFailureKind.signedOut) {
          _finish(orderId, flow,
              phase: PurchasePhase.rejected,
              error: PurchaseError.signedOut,
              exception: e);
          await session.handleSignedOut(generation: gen);
          return PurchaseStart(PurchaseStartOutcome.cancelled,
              error: PurchaseError.signedOut, exception: e);
        }
        // Anything else: go on and create the new payment.
      } on StateError {
        return const PurchaseStart(PurchaseStartOutcome.cancelled);
      }
    }

    final TrafficPurchase created;
    try {
      created = await api.buyRdTraffic(orderId, gb: gb, method: method);
    } on MacPoolApiException catch (e) {
      if (!_current(orderId, flow)) {
        return const PurchaseStart(PurchaseStartOutcome.cancelled);
      }
      final error = purchaseErrorOf(e);
      _finish(orderId, flow,
          phase: PurchasePhase.rejected, error: error, exception: e);
      if (error == PurchaseError.signedOut) {
        await session.handleSignedOut(generation: gen);
      } else if (e.kind == ApiFailureKind.rejected) {
        // The list or the payment options no longer match the portal (or,
        // for a failed replacement, the earlier payment may still be
        // pending): read them again.
        unawaited(machines.refresh());
      }
      return PurchaseStart(PurchaseStartOutcome.rejected,
          error: error, exception: e);
    } on StateError {
      return const PurchaseStart(PurchaseStartOutcome.cancelled);
    }
    if (!_current(orderId, flow)) {
      return const PurchaseStart(PurchaseStartOutcome.cancelled);
    }

    final p = created.payment;
    _progress[orderId] = _progress[orderId]!._copy(
      phase: PurchasePhase.waiting,
      paymentId: p.id,
      paymentState: p.state,
      method: p.method == PaymentMethod.other ? null : p.method,
      amountCents: p.amountCents,
      currency: p.currency,
      chargeAmountCents: p.chargeAmountCents,
      chargeCurrency: p.chargeCurrency,
      url: p.url,
    );
    _startWaiting(orderId, flow);
    await _openPage(orderId, flow);
    return const PurchaseStart(PurchaseStartOutcome.waiting);
  }

  /// Follows the order's unpaid traffic payment ([pendingPurchase]) again
  /// without creating a new one: reads it, opens its page if it is still
  /// pending, and waits as after [buy]. If it cannot be read (portal
  /// unreachable), the page from `pending_payment` is opened and waiting
  /// starts anyway.
  Future<PurchaseStart> resume(String orderId) async {
    if (_disposed || !session.isSignedIn) {
      return const PurchaseStart(PurchaseStartOutcome.cancelled);
    }
    final existing = _progress[orderId];
    if (existing?.phase == PurchasePhase.creating) {
      return const PurchaseStart(PurchaseStartOutcome.busy);
    }
    if (existing != null && existing.inProgress) {
      // Already following one: continue it.
      await openPaymentPage(orderId);
      return const PurchaseStart(PurchaseStartOutcome.waiting);
    }
    final pending = pendingPurchase(orderId);
    if (pending == null) {
      return const PurchaseStart(PurchaseStartOutcome.nothingToResume);
    }

    _flows.remove(orderId)?.stop();
    final gen = session.generation;
    final flow = _Flow(gen);
    _flows[orderId] = flow;
    _progress[orderId] = PurchaseProgress(
      orderId: orderId,
      phase: PurchasePhase.waiting,
      startedAt: _now(),
      resumed: true,
      machineWasCutOff: machines.entry(orderId)?.view.status ==
          MachineStatus.trafficExhausted,
      paymentId: pending.id,
      // `method` and the charged amount come with `pending_payment` (document
      // section 5, item 5), so they are known before the payment is read;
      // an older portal leaves them out, and the read below fills them in.
      method: pending.method == PaymentMethod.other ? null : pending.method,
      amountCents: pending.amountCents,
      currency: pending.currency,
      chargeAmountCents: pending.chargeAmountCents,
      chargeCurrency: pending.chargeCurrency,
      rdBytes: pending.rdBytes,
      url: pending.url,
      checking: true,
    );
    _notify();

    // Counts as a read in flight, so that [checkNow] does not send another.
    flow.polling = true;
    try {
      final payment = await api.getPayment(pending.id);
      flow.polling = false;
      if (!_current(orderId, flow)) {
        return const PurchaseStart(PurchaseStartOutcome.cancelled);
      }
      _progress[orderId] =
          _progress[orderId]!._copy(checking: false, lastCheckedAt: _now());
      switch (payment.state) {
        case PaymentState.confirmed:
          _confirm(orderId, flow, payment);
          return const PurchaseStart(PurchaseStartOutcome.confirmed);
        case PaymentState.failed:
          _applyFields(orderId, payment);
          _finish(orderId, flow, phase: PurchasePhase.failed);
          unawaited(machines.refresh());
          return const PurchaseStart(PurchaseStartOutcome.failed);
        case PaymentState.pending:
        case PaymentState.other:
          _applyFields(orderId, payment);
      }
    } on MacPoolApiException catch (e) {
      flow.polling = false;
      if (!_current(orderId, flow)) {
        return const PurchaseStart(PurchaseStartOutcome.cancelled);
      }
      if (e.kind == ApiFailureKind.signedOut) {
        _finish(orderId, flow,
            phase: PurchasePhase.failed,
            error: PurchaseError.signedOut,
            exception: e);
        await session.handleSignedOut(generation: gen);
        return PurchaseStart(PurchaseStartOutcome.cancelled,
            error: PurchaseError.signedOut, exception: e);
      }
      if (e.kind == ApiFailureKind.rejected &&
          e.code == ApiErrorCode.noSuchPayment) {
        _finish(orderId, flow,
            phase: PurchasePhase.failed,
            error: PurchaseError.noSuchPayment,
            exception: e);
        unawaited(machines.refresh());
        return PurchaseStart(PurchaseStartOutcome.failed,
            error: PurchaseError.noSuchPayment, exception: e);
      }
      _progress[orderId] =
          _progress[orderId]!._copy(checking: false, lastCheckError: e);
    } on StateError {
      return const PurchaseStart(PurchaseStartOutcome.cancelled);
    }
    _startWaiting(orderId, flow);
    await _openPage(orderId, flow);
    return const PurchaseStart(PurchaseStartOutcome.waiting);
  }

  /// "Continue paying": opens the checkout page of the payment awaited
  /// for [orderId] again. After the timeout this also starts a new waiting
  /// period. Returns whether the browser could be opened.
  Future<bool> openPaymentPage(String orderId) async {
    final p = _progress[orderId];
    final flow = _flows[orderId];
    if (p == null ||
        flow == null ||
        (p.phase != PurchasePhase.waiting &&
            p.phase != PurchasePhase.timedOut)) {
      return false;
    }
    if (p.phase == PurchasePhase.timedOut) {
      _progress[orderId] = p._copy(phase: PurchasePhase.waiting);
      _startWaiting(orderId, flow);
    }
    return _openPage(orderId, flow);
  }

  /// "Already paid? Check now": reads the payment at once (waiting or
  /// timed out). Joins a read already in flight.
  Future<void> checkNow(String orderId) async {
    final p = _progress[orderId];
    final flow = _flows[orderId];
    if (p == null ||
        flow == null ||
        (p.phase != PurchasePhase.waiting &&
            p.phase != PurchasePhase.timedOut)) {
      return;
    }
    flow.pollTimer?.cancel();
    flow.pollTimer = null;
    await _poll(orderId, flow);
  }

  /// Stops waiting for [orderId]'s payment here and forgets it. The
  /// payment itself stays as it is on the portal (there is no call to
  /// cancel it): if it is still unpaid it can be found again through
  /// [pendingPurchase], and paying it still adds the traffic.
  void cancel(String orderId) {
    final p = _progress[orderId];
    if (p == null || !p.inProgress) return;
    _flows.remove(orderId)?.stop();
    _progress.remove(orderId);
    _notify();
  }

  /// Forgets a finished purchase (e.g. when the UI dismisses its message).
  /// Does nothing while one is in progress.
  void dismiss(String orderId) {
    final p = _progress[orderId];
    if (p == null || p.inProgress) return;
    _flows.remove(orderId)?.stop();
    _progress.remove(orderId);
    _notify();
  }

  // ---------------------------------------------------------------------
  // Waiting

  bool _current(String orderId, _Flow flow) =>
      !_disposed &&
      identical(_flows[orderId], flow) &&
      flow.gen == session.generation &&
      (_progress[orderId]?.inProgress ?? false);

  void _startWaiting(String orderId, _Flow flow) {
    flow.timeoutTimer?.cancel();
    _progress[orderId] = _progress[orderId]!
        ._copy(deadline: _now().add(kPaymentPollTimeout));
    flow.timeoutTimer = Timer(kPaymentPollTimeout, () {
      flow.timeoutTimer = null;
      if (!_current(orderId, flow)) return;
      if (_progress[orderId]!.phase != PurchasePhase.waiting) return;
      flow.pollTimer?.cancel();
      flow.pollTimer = null;
      _progress[orderId] =
          _progress[orderId]!._copy(phase: PurchasePhase.timedOut);
      _notify();
    });
    _schedulePoll(orderId, flow, kPaymentPollInterval);
    _notify();
  }

  void _schedulePoll(String orderId, _Flow flow, Duration delay) {
    flow.pollTimer?.cancel();
    flow.pollTimer = Timer(delay, () {
      flow.pollTimer = null;
      unawaited(_poll(orderId, flow));
    });
  }

  Future<void> _poll(String orderId, _Flow flow) async {
    if (!_current(orderId, flow) || flow.polling) return;
    final id = _progress[orderId]!.paymentId;
    if (id == null) return;
    flow.polling = true;
    _progress[orderId] = _progress[orderId]!._copy(checking: true);
    _notify();
    final Payment payment;
    try {
      payment = await api.getPayment(id);
    } on MacPoolApiException catch (e) {
      flow.polling = false;
      if (!_current(orderId, flow)) return;
      if (e.kind == ApiFailureKind.signedOut) {
        _finish(orderId, flow,
            phase: PurchasePhase.failed,
            error: PurchaseError.signedOut,
            exception: e);
        await session.handleSignedOut(generation: flow.gen);
        return;
      }
      if (e.kind == ApiFailureKind.rejected &&
          e.code == ApiErrorCode.noSuchPayment) {
        _finish(orderId, flow,
            phase: PurchasePhase.failed,
            error: PurchaseError.noSuchPayment,
            exception: e);
        unawaited(machines.refresh());
        return;
      }
      // Network, portal unavailable, rate limited, unreadable answer: keep
      // waiting until the timeout.
      _progress[orderId] =
          _progress[orderId]!._copy(checking: false, lastCheckError: e);
      if (_progress[orderId]!.phase == PurchasePhase.waiting) {
        final retry = e.retryAfter;
        _schedulePoll(
            orderId,
            flow,
            retry != null && retry > kPaymentPollInterval
                ? retry
                : kPaymentPollInterval);
      }
      _notify();
      return;
    } on StateError {
      flow.polling = false;
      return;
    }
    flow.polling = false;
    if (!_current(orderId, flow)) return;
    _progress[orderId] = _progress[orderId]!._copy(
        checking: false, clearLastCheckError: true, lastCheckedAt: _now());
    switch (payment.state) {
      case PaymentState.confirmed:
        _confirm(orderId, flow, payment);
        return;
      case PaymentState.failed:
        _applyFields(orderId, payment);
        _finish(orderId, flow, phase: PurchasePhase.failed);
        return;
      case PaymentState.pending:
      case PaymentState.other:
        // A state this client does not know is not taken as an end: keep
        // waiting, the timeout still applies.
        _applyFields(orderId, payment);
        if (_progress[orderId]!.phase == PurchasePhase.waiting) {
          _schedulePoll(orderId, flow, kPaymentPollInterval);
        }
        _notify();
    }
  }

  void _applyFields(String orderId, Payment payment) {
    final p = _progress[orderId]!;
    _progress[orderId] = p._copy(
      paymentState: payment.state,
      method: payment.method == PaymentMethod.other ? null : payment.method,
      amountCents: payment.amountCents,
      currency: payment.currency,
      chargeAmountCents: payment.chargeAmountCents,
      chargeCurrency: payment.chargeCurrency,
      rdBytes: payment.rdBytes,
      url: payment.url,
      clearUrl: payment.url == null && payment.state != PaymentState.pending,
    );
  }

  void _confirm(String orderId, _Flow flow, Payment payment) {
    _applyFields(orderId, payment);
    _finish(orderId, flow,
        phase: PurchasePhase.confirmed,
        confirmedAt: payment.confirmedAt ?? _now());
    // The new traffic total shows up with the next order read.
    unawaited(machines.refresh());
  }

  Future<bool> _openPage(String orderId, _Flow flow) async {
    final target = _progress[orderId]?.url;
    final uri = target == null ? null : Uri.tryParse(target);
    var ok = false;
    if (uri != null) {
      try {
        ok = await openUrl(uri);
      } catch (_) {
        ok = false;
      }
    }
    if (!_current(orderId, flow)) return ok;
    _progress[orderId] = _progress[orderId]!._copy(openFailed: !ok);
    _notify();
    return ok;
  }

  void _finish(
    String orderId,
    _Flow flow, {
    required PurchasePhase phase,
    PurchaseError? error,
    MacPoolApiException? exception,
    DateTime? confirmedAt,
  }) {
    flow.stop();
    _progress[orderId] = _progress[orderId]!._copy(
      phase: phase,
      checking: false,
      clearLastCheckError: true,
      error: error,
      exception: exception,
      confirmedAt: confirmedAt,
    );
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    session.removeListener(_onSession);
    machines.removeListener(_onMachines);
    for (final f in _flows.values) {
      f.stop();
    }
    super.dispose();
  }

  @override
  String toString() =>
      'TrafficPurchaseController(${_progress.values.join(', ')})';
}
