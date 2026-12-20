import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'format.dart';
import 'icons.dart';
import 'layout.dart';
import 'machine_card.dart';
import 'machine_list.dart';
import 'portal_failure.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

// Buying traffic (design B5) and waiting for the payment (B6), as one page
// per order: the pack choice while nothing is being bought, the payment's
// progress while one is. What can be bought comes from
// TrafficPurchaseController.offerFor only; packs and prices come from the
// order.

/// Opens the buy page of an order; [fresh]: skip the offer to continue an
/// unpaid payment (the customer chose "start a new one").
typedef BuyCallback = void Function(Order order, {bool fresh});

/// How the "Buy data" entry of a machine looks.
@immutable
class BuyEntry {
  const BuyEntry({
    required this.visible,
    required this.enabled,
    required this.emphasised,
    this.block,
  });

  /// Shown at all. Hidden where buying makes no sense (no acceleration,
  /// acceleration off, no machine, moving, on hold).
  final bool visible;

  /// Buying is possible ([PackOffer.canBuy]).
  final bool enabled;

  /// The traffic is used up: buying is the main action.
  final bool emphasised;

  /// Why it is disabled, when visible but not enabled.
  final PackOfferBlock? block;
}

/// The "Buy data" entry for [entry] from its [offer].
BuyEntry buyEntryOf(PackOffer offer, MachineEntry entry) {
  final emphasised = entry.view.status == MachineStatus.trafficExhausted;
  final block = offer.block;
  if (block == null) {
    return BuyEntry(visible: true, enabled: true, emphasised: emphasised);
  }
  final visible = switch (block) {
    PackOfferBlock.noPacks ||
    PackOfferBlock.paymentsClosed ||
    PackOfferBlock.inGrace ||
    PackOfferBlock.paymentOptionsUnknown =>
      true,
    _ => false,
  };
  return BuyEntry(
      visible: visible, enabled: false, emphasised: false, block: block);
}

/// A short reason next to a disabled "Buy data".
String blockShortText(MacPoolStrings s, PackOfferBlock b) => switch (b) {
      PackOfferBlock.noPacks => s[S.noPacksNow],
      PackOfferBlock.paymentsClosed => s[S.paymentsClosed],
      PackOfferBlock.inGrace => s[S.graceNoBuy],
      PackOfferBlock.paymentOptionsUnknown => s[S.optionsUnknownShort],
      _ => blockText(s, b),
    };

/// Why nothing can be bought, as a sentence for the buy page.
String blockText(MacPoolStrings s, PackOfferBlock b) => switch (b) {
      PackOfferBlock.noPacks => s[S.blockNoPacks],
      PackOfferBlock.paymentsClosed => s[S.blockPaymentsClosed],
      PackOfferBlock.inGrace => s[S.blockGrace],
      PackOfferBlock.accelerationOff => s[S.blockAccelOff],
      PackOfferBlock.noAcceleration => s[S.blockNoAccel],
      PackOfferBlock.orderMoving => s[S.blockMoving],
      PackOfferBlock.orderOnHold => s[S.blockOnHold],
      PackOfferBlock.notAMachine => s[S.blockNotAMachine],
      PackOfferBlock.paymentOptionsUnknown => s[S.blockOptionsUnknown],
      PackOfferBlock.noSuchOrder => s[S.orderGoneBody],
    };

/// Why creating a payment was refused.
String purchaseErrorText(MacPoolStrings s, PurchaseError? e) => switch (e) {
      PurchaseError.packNotForSale => s[S.rejectPackNotForSale],
      PurchaseError.rdHubNotOn => s[S.rejectRdHubNotOn],
      PurchaseError.orderInGrace => s[S.rejectInGrace],
      PurchaseError.paymentMethodUnavailable => s[S.rejectMethodUnavailable],
      PurchaseError.rdHubUnavailable => s[S.rejectRdHubUnavailable],
      PurchaseError.machineNotInService => s[S.rejectNotInService],
      PurchaseError.orderOnHold => s[S.rejectOnHold],
      PurchaseError.orderEnding => s[S.rejectEnding],
      PurchaseError.orderMoving => s[S.rejectMoving],
      PurchaseError.accountSuspended => s[S.rejectSuspended],
      PurchaseError.paymentProviderError => s[S.rejectProviderError],
      PurchaseError.paymentsUnavailable => s[S.rejectPaymentsUnavailable],
      PurchaseError.noSuchOrder => s[S.rejectNoSuchOrder],
      PurchaseError.network => s[S.rejectNetwork],
      PurchaseError.serviceUnavailable => s[S.rejectService],
      _ => s[S.rejectOther],
    };

/// "50 GB" for a purchase: the pack chosen, or the bytes of the payment.
String? purchaseSize(PurchaseProgress p) {
  final gb = p.gb;
  if (gb != null) return '$gb GB';
  final bytes = p.rdBytes;
  return bytes == null ? null : formatPackBytes(bytes);
}

/// The amount of an unpaid payment: what is actually charged when
/// `pending_payment` says so (Alipay), else the price.
String pendingAmountText(PendingPayment p) {
  final charge = p.chargeAmountCents;
  final chargeCurrency = p.chargeCurrency;
  return charge != null && chargeCurrency != null
      ? formatMoney(charge, chargeCurrency)
      : formatMoney(p.amountCents, p.currency);
}

/// The pack of a purchase in GB, when it is a whole number.
int? purchaseGb(PurchaseProgress p) => p.gb ?? wholeGb(p.rdBytes);

String _methodName(MacPoolStrings s, PaymentMethod m) =>
    m == PaymentMethod.alipay ? s[S.methodAlipay] : s[S.methodCard];

/// A currency's name in sentences ("美元", "USD").
String _currencyWord(MacPoolStrings s, String code) {
  if (!s.isZh) return code;
  return switch (code.toUpperCase()) {
    'USD' => '美元',
    'CNY' => '元',
    _ => code,
  };
}

String _rate(int rateMilli) =>
    '${rateMilli ~/ 1000}.${(rateMilli % 1000).toString().padLeft(3, '0').substring(0, 2)}';

/// The buy page of one order.
class TrafficPurchasePage extends StatefulWidget {
  const TrafficPurchasePage({
    super.key,
    required this.orderId,
    required this.machines,
    required this.purchases,
    required this.links,
    required this.now,
    required this.onBack,
    required this.onConnect,
    this.backLabel,
    this.fresh = false,
    this.notices = const [],
  });

  final String orderId;
  final MachinesController machines;
  final TrafficPurchaseController purchases;
  final PortalLinks links;
  final DateTime Function() now;
  final VoidCallback onBack;
  final OrderCallback onConnect;

  /// The back button's text. Null: "Back to machine details".
  final String? backLabel;

  /// Start without the offer to continue an unpaid payment.
  final bool fresh;
  final List<Widget> notices;

  @override
  State<TrafficPurchasePage> createState() => _TrafficPurchasePageState();
}

class _TrafficPurchasePageState extends State<TrafficPurchasePage> {
  int? _gb;
  late bool _startNew = widget.fresh;
  bool _notOffered = false;
  bool _linkCopied = false;
  Timer? _copiedTimer;
  late final _portal = PortalOpenTracker<int>(widget.links, () {
    if (mounted) setState(() {});
  });

  String get _id => widget.orderId;
  TrafficPurchaseController get _purchases => widget.purchases;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _portal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(
          [widget.machines, widget.purchases, widget.links]),
      builder: (context, _) {
        final m = widget.machines;
        final n = widget.now();
        final entry = m.entry(_id);
        final p = _purchases.purchase(_id);
        final children = <Widget>[_topBar(context, m, n)];
        if (entry == null) {
          children.addAll(widget.notices);
          children.add(m.status == MachineListStatus.ready
              ? _gone(context)
              : const MpSkeletonCard());
        } else if (p != null) {
          children.addAll(widget.notices);
          children.add(_payment(context, entry, p));
        } else {
          children.add(_head(context, entry));
          children.addAll(widget.notices);
          children.addAll(_selection(context, entry, n));
        }
        return Column(
          key: const ValueKey('macpool-buy-page'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: 16),
              children[i],
            ],
          ],
        );
      },
    );
  }

  // -----------------------------------------------------------------------
  // Top

  Widget _topBar(BuildContext context, MachinesController m, DateTime n) {
    final s = context.s;
    final label = widget.backLabel ?? s[S.backToDetails];
    if (context.mpLayout.phone) {
      // The time goes under the way back when both do not fit.
      return Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          MpButton(
            key: const ValueKey('macpool-buy-back'),
            kind: ButtonKind.quiet,
            label: label,
            icon: MacPoolIcons.arrowLeft,
            onPressed: widget.onBack,
          ),
          if (m.status != MachineListStatus.idle)
            MachinesRefreshRow(machines: m, now: n),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: MpButton(
              key: const ValueKey('macpool-buy-back'),
              kind: ButtonKind.quiet,
              label: label,
              icon: MacPoolIcons.arrowLeft,
              onPressed: widget.onBack,
            ),
          ),
        ),
        const SizedBox(width: 12),
        if (m.status != MachineListStatus.idle)
          MachinesRefreshRow(machines: m, now: n),
      ],
    );
  }

  Widget _gone(BuildContext context) {
    final s = context.s;
    return EmptyStateBlock(
      key: const ValueKey('macpool-buy-gone'),
      icon: MacPoolIcons.monitor,
      title: s[S.orderGoneTitle],
      body: s[S.orderGoneBody],
      action: MpButton(
        label: widget.backLabel ?? s[S.backToDetails],
        icon: MacPoolIcons.arrowLeft,
        onPressed: widget.onBack,
      ),
    );
  }

  Widget _head(BuildContext context, MachineEntry entry) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
            header: true, child: Text(s[S.buyTitle], style: text.title1)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(machineName(s, entry.order),
                style: text.callout
                    .copyWith(fontWeight: MacPoolMetrics.weightSemibold)),
            Text(shortOrderNumber(entry.order.id),
                style: text.mono(MacPoolMetrics.textFootnote,
                    color: t.textSecondary)),
          ],
        ),
      ],
    );
  }

  // -----------------------------------------------------------------------
  // Choosing a pack (B5)

  List<Widget> _selection(
      BuildContext context, MachineEntry entry, DateTime n) {
    final s = context.s;
    final stale = widget.machines.isStale;
    final offer = _purchases.offerFor(_id);
    final out = <Widget>[];

    if (stale) {
      out.add(MpNote(
        key: const ValueKey('macpool-buy-stale'),
        tone: Tone.warning,
        icon: MacPoolIcons.cloudOff,
        child: Text(s[S.buyStale]),
      ));
    }

    final pending = _purchases.pendingPurchase(_id);
    if (pending != null && !_startNew) {
      out.add(KeyedSubtree(
        key: const ValueKey('macpool-buy-unpaid'),
        child: MpNote(
          tone: Tone.info,
          icon: MacPoolIcons.clock3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.f(S.unpaidNote, {
                'item': pending.rdBytes == null
                    ? s[S.buyTitle]
                    : formatPackBytes(pending.rdBytes!),
                'amount': pendingAmountText(pending),
              })),
              const SizedBox(height: 4),
              Wrap(
                spacing: 16,
                children: [
                  MpNoteAction(
                    key: const ValueKey('macpool-buy-resume'),
                    label: s[S.continuePaying],
                    trailingIcon: MacPoolIcons.arrowUpRight,
                    semanticLabel:
                        '${s[S.continuePaying]} (${s[S.opensInBrowser]})',
                    onPressed: () => _purchases.resume(_id),
                  ),
                  MpNoteAction(
                    key: const ValueKey('macpool-buy-start-new'),
                    label: s[S.startNew],
                    onPressed: () => setState(() => _startNew = true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ));
    }

    if (_notOffered) {
      out.add(MpNote(
        key: const ValueKey('macpool-buy-not-offered'),
        tone: Tone.warning,
        icon: MacPoolIcons.triangleAlert,
        child: Text(s[S.notOfferedNow]),
      ));
    }

    final block = offer.block;
    if (block != null) {
      out.add(_blocked(context, entry, block));
      return out;
    }

    final packs = offer.packs;
    final chosen = offer.pack(_gb ?? -1) ?? packs.first;
    final traffic = entry.order.rdHub?.traffic;
    final left = <Widget>[
      _currentTraffic(context, traffic, entry),
      MpBlock(
        key: const ValueKey('macpool-buy-packs'),
        title: s[S.choosePack],
        children: [
          Semantics(
            container: true,
            label: s[S.choosePack],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < packs.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  MpOption(
                    key: ValueKey('macpool-pack-${packs[i].gb}'),
                    selected: packs[i].gb == chosen.gb,
                    label: '${packs[i].gb} GB',
                    trailing: formatMoney(packs[i].cents, packs[i].currency),
                    onTap: () => setState(() => _gb = packs[i].gb),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ];
    final bill = _bill(context, offer, chosen, stale);
    out.add(LayoutBuilder(builder: (context, c) {
      Widget column(List<Widget> items) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(height: 16),
                items[i],
              ],
            ],
          );
      if (c.maxWidth < 600) return column([...left, bill]);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: column(left)),
          SizedBox(width: c.maxWidth < 740 ? 20 : 32),
          Expanded(child: bill),
        ],
      );
    }));
    return out;
  }

  Widget _currentTraffic(
      BuildContext context, RdTraffic? traffic, MachineEntry entry) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final children = <Widget>[];
    if (traffic == null || traffic.totalBytes <= 0) {
      children.add(Text(s[S.noTrafficYet],
          style: text.callout.copyWith(color: t.textSecondary)));
    } else {
      final out = entry.view.status == MachineStatus.trafficExhausted;
      final low = !out &&
          traffic.remainingBytes < traffic.totalBytes * kLowTrafficShare;
      final tone = out
          ? Tone.danger
          : low
              ? Tone.warning
              : null;
      final color = tone?.ink(t) ?? t.text;
      children.add(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 12,
            children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: '${s[S.remaining]} '),
                  TextSpan(
                    text: formatBytes(traffic.remainingBytes),
                    style: text.title3.copyWith(color: color),
                  ),
                ]),
                style: text.callout.copyWith(color: color),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                    s.f(S.usedOfTotal, {
                      'used': formatBytes(traffic.usedBytes),
                      'total': formatBytes(traffic.totalBytes),
                    }),
                    style: text.footnote),
              ),
            ],
          ),
          const SizedBox(height: 8),
          MpMeter(
              height: 8,
              fraction: traffic.usedBytes / traffic.totalBytes,
              tone: tone),
        ],
      ));
    }
    return KeyedSubtree(
      key: const ValueKey('macpool-buy-current'),
      child: MpBlock(title: s[S.currentTraffic], children: children),
    );
  }

  Widget _bill(
      BuildContext context, PackOffer offer, PackChoice pack, bool stale) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final creating =
        _purchases.purchase(_id)?.phase == PurchasePhase.creating;
    final enabled = !stale && !creating;
    final methods = offer.methods;
    final amount = formatMoney(pack.cents, pack.currency);

    Widget payButton(PaymentMethod m, {required bool primary}) {
      final label = methods.length == 1
          ? s.f(S.payAmount, {'amount': amount})
          : m == PaymentMethod.alipay
              ? s[S.payAlipay]
              : s[S.payCard];
      return MpButton(
        key: ValueKey('macpool-pay-${m.wire}'),
        kind: primary ? ButtonKind.primary : ButtonKind.secondary,
        size: ButtonSize.large,
        expand: true,
        label: label,
        semanticLabel: '$label (${s[S.opensInBrowser]})',
        onPressed: enabled ? () => _pay(pack.gb, m) : null,
      );
    }

    // Alipay first and quieter, card last as the main button (the design).
    final ordered = [
      for (final m in methods)
        if (m == PaymentMethod.alipay) m,
      for (final m in methods)
        if (m != PaymentMethod.alipay) m,
    ];
    final buttons = [
      for (final m in ordered) payButton(m, primary: m == ordered.last),
    ];

    final alipay = widget.machines.paymentOptions?.alipay;
    final estimate = pack.alipayEstimateCents;
    final alipayLine = methods.contains(PaymentMethod.alipay) &&
            alipay != null &&
            estimate != null
        ? Text(
            s.f(S.alipayEstimate, {
              'price': _currencyWord(s, alipay.priceCurrency),
              'charge': _currencyWord(s, alipay.currency),
              'rate': _rate(alipay.rateMilli),
              'amount': formatMoney(estimate, pack.alipayCurrency ?? ''),
            }),
            key: const ValueKey('macpool-alipay-estimate'),
            style: text.footnote)
        : null;

    return Padding(
      key: const ValueKey('macpool-buy-bill'),
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
              header: true,
              child: Text(s[S.beforeYouPay], style: text.headline)),
          const SizedBox(height: 16),
          MpPoints(points: [
            s[S.ruleThisMachine],
            s[S.ruleNoExpiry],
            s[S.ruleCutOff],
          ]),
          const SizedBox(height: 24),
          const MpSeparator(),
          const SizedBox(height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(s[S.total],
                    style: text.callout
                        .copyWith(fontWeight: MacPoolMetrics.weightSemibold)),
              ),
              Text(amount,
                  key: const ValueKey('macpool-buy-total'),
                  style: text.title1),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, c) {
            // A phone: one under the other, across the width (the
            // design's `.android .receipt .btn`).
            if (buttons.length == 1 ||
                c.maxWidth < 300 ||
                context.mpLayout.phone) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < buttons.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    buttons[i],
                  ],
                ],
              );
            }
            return Row(
              children: [
                for (var i = 0; i < buttons.length; i++) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(child: buttons[i]),
                ],
              ],
            );
          }),
          if (alipayLine != null) ...[const SizedBox(height: 12), alipayLine],
          const SizedBox(height: 12),
          Text(s[S.ruleBrowser],
              style: text.footnote.copyWith(color: t.textSecondary)),
        ],
      ),
    );
  }

  Future<void> _pay(int gb, PaymentMethod method) async {
    setState(() => _notOffered = false);
    final r = await _purchases.buy(_id, gb: gb, method: method);
    if (!mounted) return;
    setState(() {
      if (r.outcome == PurchaseStartOutcome.notOffered) {
        _notOffered = true;
      } else {
        _startNew = false;
      }
    });
  }

  Widget _blocked(
      BuildContext context, MachineEntry entry, PackOfferBlock block) {
    final s = context.s;
    final renew = block == PackOfferBlock.inGrace;
    final failure = _portal.noteFor(0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EmptyStateBlock(
          key: const ValueKey('macpool-buy-blocked'),
          icon: MacPoolIcons.shoppingBag,
          title: s[S.blockedTitle],
          body: blockText(s, block),
          action: Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              MpButton(
                kind: renew ? ButtonKind.secondary : ButtonKind.primary,
                label: widget.backLabel ?? s[S.backToDetails],
                icon: MacPoolIcons.arrowLeft,
                onPressed: widget.onBack,
              ),
              if (renew)
                MpButton(
                  key: const ValueKey('macpool-buy-renew'),
                  label: s[S.renew],
                  semanticLabel: '${s[S.renew]} (${s[S.opensInBrowser]})',
                  trailingIcon: MacPoolIcons.arrowUpRight,
                  busy: widget.links.pendingPath == WebPaths.renew(_id),
                  onPressed: widget.machines.isStale
                      ? null
                      : () => _portal.open(WebPaths.renew(_id), 0),
                ),
            ],
          ),
        ),
        if (failure != null) ...[const SizedBox(height: 16), failure],
      ],
    );
  }

  // -----------------------------------------------------------------------
  // The payment (B6)

  Widget _payment(
      BuildContext context, MachineEntry entry, PurchaseProgress p) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final order = entry.order;
    final stale = widget.machines.isStale;
    final offer = _purchases.offerFor(_id);

    late final MacPoolIconData icon;
    Tone? tone;
    var busy = false;
    late final String title;
    String? body;
    var cutOff = false;
    switch (p.phase) {
      case PurchasePhase.creating:
        icon = MacPoolIcons.creditCard;
        tone = Tone.info;
        busy = true;
        title = s[S.payCreatingTitle];
      case PurchasePhase.waiting:
        if (p.openFailed) {
          icon = MacPoolIcons.triangleAlert;
          tone = Tone.warning;
          title = s[S.payBrowserTitle];
          body = s[S.payBrowserBody];
        } else {
          icon = MacPoolIcons.creditCard;
          title = s[S.payWaitingTitle];
          body = s[S.payWaitingBody];
        }
      case PurchasePhase.timedOut:
        icon = MacPoolIcons.clock3;
        tone = Tone.warning;
        title = s[S.payTimedOutTitle];
        body = s[S.payTimedOutBody];
      case PurchasePhase.confirmed:
        icon = MacPoolIcons.circleCheck;
        tone = Tone.success;
        title = s[S.payConfirmedTitle];
        body = p.machineWasCutOff
            ? '${s[S.payConfirmedBody]}${s.isZh ? '' : ' '}'
                '${s[S.payConfirmedCutOff]}'
            : s[S.payConfirmedBody];
        cutOff = p.machineWasCutOff;
      case PurchasePhase.failed:
        icon = MacPoolIcons.circleAlert;
        tone = Tone.danger;
        title = s[S.payFailedTitle];
        body = p.error == PurchaseError.noSuchPayment
            ? s[S.payGoneBody]
            : s[S.payFailedBody];
      case PurchasePhase.rejected:
        icon = MacPoolIcons.circleAlert;
        tone = Tone.danger;
        title = s[S.payRejectedTitle];
        body = purchaseErrorText(s, p.error);
    }

    // The receipt.
    final rows = <(String, String, Key?)>[
      (s[S.payMachine], machineName(s, order), null),
    ];
    final size = purchaseSize(p);
    if (size != null) {
      rows.add((s[S.payItem], s.f(S.payItemValue, {'size': size}), null));
    }
    final method = p.method;
    if (method != null && method != PaymentMethod.other) {
      rows.add((s[S.payMethod], _methodName(s, method), null));
    }
    String? totalText;
    var estimated = false;
    final price = p.amountCents == null || p.currency == null
        ? null
        : formatMoney(p.amountCents!, p.currency!);
    if (method == PaymentMethod.alipay) {
      final charge = p.chargeAmountCents;
      final chargeCurrency = p.chargeCurrency;
      if (charge != null && chargeCurrency != null) {
        totalText = formatMoney(charge, chargeCurrency);
      } else {
        final alipay = widget.machines.paymentOptions?.alipay;
        final cents = p.amountCents;
        final e = alipay == null || cents == null
            ? null
            : estimateAlipayCents(cents, alipay);
        if (e != null) {
          totalText =
              s.f(S.approxAmount, {'amount': formatMoney(e, alipay!.currency)});
          estimated = true;
        }
      }
      if (price != null) rows.add((s[S.payPrice], price, null));
    }
    totalText ??= price;
    final traffic = order.rdHub?.traffic;

    Widget row(String label, String value,
            {Key? key, TextStyle? style, bool strong = false}) =>
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: text.callout.copyWith(color: t.textSecondary)),
            const SizedBox(width: 16),
            Expanded(
              child: Text(value,
                  key: key,
                  textAlign: TextAlign.end,
                  style: style ??
                      text.callout.copyWith(
                          fontWeight: strong
                              ? MacPoolMetrics.weightSemibold
                              : MacPoolMetrics.weightNormal)),
            ),
          ],
        );

    final receipt = Container(
      key: const ValueKey('macpool-pay-receipt'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(MacPoolMetrics.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final r in rows) ...[
            row(r.$1, r.$2),
            const SizedBox(height: 12),
          ],
          if (totalText != null) ...[
            const MpSeparator(),
            const SizedBox(height: 12),
            row(s[S.total], totalText,
                key: const ValueKey('macpool-pay-total'), strong: true),
          ],
          if (estimated) ...[
            const SizedBox(height: 4),
            Text(s[S.estimateNote],
                key: const ValueKey('macpool-pay-estimate'),
                textAlign: TextAlign.end,
                style: text.footnote),
          ],
          if (p.phase == PurchasePhase.confirmed && traffic != null) ...[
            const SizedBox(height: 12),
            const MpSeparator(),
            const SizedBox(height: 12),
            row(s[S.remainingNow], formatBytes(traffic.remainingBytes),
                key: const ValueKey('macpool-pay-remaining'), strong: true),
            const SizedBox(height: 4),
            Text(
                s.f(S.usedOfTotal, {
                  'used': formatBytes(traffic.usedBytes),
                  'total': formatBytes(traffic.totalBytes),
                }),
                key: const ValueKey('macpool-pay-new-total'),
                textAlign: TextAlign.end,
                style: text.footnote),
          ],
        ],
      ),
    );

    final children = <Widget>[
      MpEmblem(icon: icon, tone: tone, busy: busy),
      Semantics(
        header: true,
        child: Text(title,
            key: ValueKey('macpool-pay-phase-${p.phase.name}'),
            textAlign: TextAlign.center,
            style: text.title1),
      ),
      if (body != null)
        mpParagraph(context, body,
            key: cutOff ? const ValueKey('macpool-pay-cut-off') : null,
            textAlign: TextAlign.center,
            style: text.callout.copyWith(color: t.textSecondary)),
      receipt,
    ];

    // The checkout link, when the browser did not open.
    final url = p.url;
    if (p.phase == PurchasePhase.waiting && p.openFailed && url != null) {
      children.add(_payLink(context, url));
    }

    // Progress of the wait.
    if (p.inProgress && p.phase != PurchasePhase.creating) {
      final e = p.lastCheckError;
      if (e != null) {
        children.add(MpNote(
          key: const ValueKey('macpool-pay-check-failed'),
          tone: Tone.warning,
          icon: MacPoolIcons.cloudOff,
          child: Text(switch (e.kind) {
            ApiFailureKind.network => s[S.checkFailedNetwork],
            ApiFailureKind.serviceUnavailable => s[S.checkFailedService],
            _ => s[S.checkFailedOther],
          }),
        ));
      } else if (p.phase == PurchasePhase.waiting) {
        children.add(Row(
          key: const ValueKey('macpool-pay-waiting'),
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            p.checking
                ? MpSpinner(size: 14, color: t.info)
                : _BlinkDot(color: t.info),
            const SizedBox(width: 8),
            Flexible(
              child: Text(s[S.payWaitingResult],
                  style: text.callout.copyWith(color: t.info)),
            ),
          ],
        ));
      }
    }

    children.add(_paymentActions(context, entry, p, offer, stale));

    if (p.inProgress && p.phase != PurchasePhase.creating) {
      children.add(Text(s[S.stopWaitingHint],
          textAlign: TextAlign.center, style: text.footnote));
    }

    return Center(
      child: ConstrainedBox(
        key: const ValueKey('macpool-payment'),
        constraints: const BoxConstraints(maxWidth: 468),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) SizedBox(height: i == 1 ? 16 : 20),
                if (children[i] is Container ||
                    children[i] is MpNote ||
                    children[i] is _PayLink)
                  SizedBox(width: double.infinity, child: children[i])
                else
                  children[i],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _payLink(BuildContext context, String url) {
    final s = context.s;
    return _PayLink(
      url: url,
      copied: _linkCopied,
      label: s[S.payLink],
      copyLabel: _linkCopied ? s[S.copied] : s[S.copyLink],
      onCopy: () async {
        await Clipboard.setData(ClipboardData(text: url));
        if (!mounted) return;
        _copiedTimer?.cancel();
        setState(() => _linkCopied = true);
        _copiedTimer = Timer(MpCopyButton.confirmFor, () {
          if (mounted) setState(() => _linkCopied = false);
        });
      },
    );
  }

  Widget _paymentActions(BuildContext context, MachineEntry entry,
      PurchaseProgress p, PackOffer offer, bool stale) {
    final s = context.s;
    final order = entry.order;
    final primary = <Widget>[];
    final secondary = <Widget>[];

    MpButton big(String key, String label, VoidCallback? onPressed,
            {ButtonKind kind = ButtonKind.primary,
            bool busy = false,
            bool external = false}) =>
        MpButton(
          key: ValueKey(key),
          kind: kind,
          size: ButtonSize.large,
          label: label,
          busy: busy,
          semanticLabel: external ? '$label (${s[S.opensInBrowser]})' : null,
          trailingIcon: external ? MacPoolIcons.arrowUpRight : null,
          onPressed: onPressed,
        );

    MpButton link(String key, String label, VoidCallback? onPressed,
            {ButtonKind kind = ButtonKind.text, bool busy = false}) =>
        MpButton(
          key: ValueKey(key),
          kind: kind,
          label: label,
          busy: busy,
          onPressed: onPressed,
        );

    // "Pay another way": the same pack with each other method on offer.
    List<Widget> otherWays() {
      final gb = purchaseGb(p);
      if (stale || !offer.canBuy || gb == null || offer.pack(gb) == null) {
        return const [];
      }
      return [
        for (final m in offer.methods)
          if (m != p.method)
            link(
              'macpool-pay-instead-${m.wire}',
              m == PaymentMethod.alipay
                  ? s[S.payInsteadAlipay]
                  : s[S.payInsteadCard],
              () => _pay(gb, m),
            ),
      ];
    }

    final checkNow = link('macpool-pay-check-now', s[S.iHavePaid],
        () => _purchases.checkNow(_id),
        busy: p.checking);
    final stop = link('macpool-pay-stop', s[S.stopWaiting],
        () => _purchases.cancel(_id),
        kind: ButtonKind.quiet);
    final later = big('macpool-pay-later', s[S.payLater], widget.onBack,
        kind: ButtonKind.secondary);

    switch (p.phase) {
      case PurchasePhase.creating:
        break;
      case PurchasePhase.waiting:
        primary.addAll([
          later,
          big('macpool-pay-reopen', s[S.reopenPayPage],
              p.url == null ? null : () => _purchases.openPaymentPage(_id),
              external: true),
        ]);
        secondary.addAll([checkNow, ...otherWays(), stop]);
      case PurchasePhase.timedOut:
        primary.addAll([
          big('macpool-pay-continue', s[S.continuePaying],
              p.url == null ? null : () => _purchases.openPaymentPage(_id),
              kind: ButtonKind.secondary, external: true),
          big('macpool-pay-check-now-main', s[S.iHavePaid],
              () => _purchases.checkNow(_id),
              busy: p.checking),
        ]);
        secondary.addAll([
          ...otherWays(),
          link('macpool-pay-later-link', s[S.payLater], widget.onBack),
          stop,
        ]);
      case PurchasePhase.confirmed:
        void done() {
          _purchases.dismiss(_id);
          widget.onBack();
        }
        if (entry.view.canConnect) {
          primary.addAll([
            big('macpool-pay-done', s[S.done], done,
                kind: ButtonKind.secondary),
            big('macpool-pay-connect', s[S.connect],
                () => widget.onConnect(order)),
          ]);
        } else {
          primary.add(big('macpool-pay-done', s[S.done], done));
        }
      case PurchasePhase.failed:
      case PurchasePhase.rejected:
        primary.addAll([
          big('macpool-pay-back', widget.backLabel ?? s[S.backToDetails], () {
            _purchases.dismiss(_id);
            widget.onBack();
          }, kind: ButtonKind.secondary),
          big(
              'macpool-pay-again',
              p.phase == PurchasePhase.failed ? s[S.buyAgain] : s[S.retryNow],
              () => _purchases.dismiss(_id)),
        ]);
    }

    return Column(
      children: [
        if (primary.isNotEmpty)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: primary,
          ),
        if (secondary.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 20,
            runSpacing: 4,
            children: secondary,
          ),
        ],
      ],
    );
  }
}

/// The checkout link to copy (`.paylink`).
class _PayLink extends StatelessWidget {
  const _PayLink({
    required this.url,
    required this.copied,
    required this.label,
    required this.copyLabel,
    required this.onCopy,
  });

  final String url;
  final bool copied;
  final String label;
  final String copyLabel;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final text = context.mpText;
    return Container(
      key: const ValueKey('macpool-pay-link'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(MacPoolMetrics.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: text.footnote)),
              MpButton(
                key: const ValueKey('macpool-pay-copy-link'),
                kind: ButtonKind.text,
                icon: copied ? MacPoolIcons.check : MacPoolIcons.copy,
                label: copyLabel,
                onPressed: onCopy,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(url,
              style: text.mono(MacPoolMetrics.textFootnote, color: t.text)),
        ],
      ),
    );
  }
}

/// `.dot.blink`: a dot that fades in and out.
class _BlinkDot extends StatefulWidget {
  const _BlinkDot({required this.color});

  final Color color;

  @override
  State<_BlinkDot> createState() => _BlinkDotState();
}

class _BlinkDotState extends State<_BlinkDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          // 1 -> 0.25 -> 1 over one period.
          final v = _c.value;
          final o = 1 - 0.75 * (v < 0.5 ? v * 2 : (1 - v) * 2);
          return Opacity(opacity: o, child: child);
        },
        child: MpDot(color: widget.color, size: 8),
      );
}
