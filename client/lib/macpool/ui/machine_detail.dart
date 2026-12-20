import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'acceleration.dart';
import 'art.dart';
import 'format.dart';
import 'icons.dart';
import 'layout.dart';
import 'machine_card.dart';
import 'machine_list.dart';
import 'portal_failure.dart';
import 'strings.dart';
import 'theme.dart';
import 'traffic_purchase.dart';
import 'widgets.dart';

// One machine (design B2): how to connect, acceleration, the other tools,
// the Mac's login, the rental and the pages that stay on the portal. What
// can be done comes from the API layer's MachineView only.

/// Where a portal page was opened from: its failure is shown there.
enum _Origin { notes, rental, operations }

/// One portal page in the operations list.
class _PortalOp {
  const _PortalOp(this.id, this.label, this.path, {this.danger = false});

  final String id;
  final String label;
  final String path;
  final bool danger;
}

class MachineDetailPage extends StatefulWidget {
  const MachineDetailPage({
    super.key,
    required this.orderId,
    required this.machines,
    required this.links,
    required this.now,
    required this.onBack,
    required this.onConnect,
    required this.onToggleAcceleration,
    required this.onOpenDownload,
    required this.purchases,
    required this.onBuyTraffic,
    this.toolDownloads = const {},
    this.notices = const [],
    this.focusOtherTools = false,
    this.focusRequest = 0,
    this.backLabel,
    this.showConnect = true,
  });

  /// "Connect" in the page's head. False on a phone, where it is in the
  /// action bar at the foot of the screen.
  final bool showConnect;

  /// The order shown. Looked up in [machines] on every build, so the page
  /// follows list refreshes.
  final String orderId;
  final MachinesController machines;
  final PortalLinks links;
  final DateTime Function() now;
  final VoidCallback onBack;
  final OrderCallback onConnect;

  /// The switch or "Turn on acceleration" was used: confirm, then switch.
  final AccelerationCallback onToggleAcceleration;

  /// Opens a download page of another tool.
  final ValueChanged<String> onOpenDownload;

  /// The client config's `tool_downloads`.
  final Map<String, String> toolDownloads;

  /// Buying traffic: what can be bought, purchases under way.
  final TrafficPurchaseController purchases;

  /// Opens the buy page.
  final BuyCallback onBuyTraffic;

  /// The back button's text. Null: "My machines".
  final String? backLabel;

  /// Notes from the shell (update available, account).
  final List<Widget> notices;

  /// Scroll the "use another tool" block into view when the page opens.
  final bool focusOtherTools;

  /// With [focusOtherTools]: a new value scrolls the block into view again
  /// on a page that is already open.
  final int focusRequest;

  @override
  State<MachineDetailPage> createState() => _MachineDetailPageState();
}

class _MachineDetailPageState extends State<MachineDetailPage> {
  final _toolsKey = GlobalKey();

  /// The last portal page that could not be opened, and from where.
  late final _portal = PortalOpenTracker<_Origin>(widget.links, () {
    if (mounted) setState(() {});
  });

  @override
  void dispose() {
    _portal.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.focusOtherTools) _scrollToTools();
  }

  @override
  void didUpdateWidget(MachineDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusOtherTools &&
        (!oldWidget.focusOtherTools ||
            oldWidget.focusRequest != widget.focusRequest)) {
      _scrollToTools();
    }
  }

  void _scrollToTools() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _toolsKey.currentContext;
      if (c != null && mounted) Scrollable.ensureVisible(c);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(
          [widget.machines, widget.links, widget.purchases]),
      builder: (context, _) {
        final m = widget.machines;
        final n = widget.now();
        final entry = m.entry(widget.orderId);
        final children = <Widget>[_topBar(context, m, n)];
        if (entry == null) {
          children.addAll(widget.notices);
          if (m.status == MachineListStatus.ready) {
            children.add(_gone(context));
          } else {
            children.add(const MpSkeletonCard());
          }
        } else {
          children.add(_head(context, entry, n));
          children.addAll(widget.notices);
          if (m.isStale) children.add(MachinesStaleBanner(machines: m, now: n));
          children.addAll(_notes(context, entry, n));
          children.add(_body(context, entry, n));
        }
        return Column(
          key: const ValueKey('macpool-machine-detail'),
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

  bool get _stale => widget.machines.isStale;

  // -----------------------------------------------------------------------
  // Top

  Widget _topBar(BuildContext context, MachinesController m, DateTime n) {
    final s = context.s;
    final back = MpButton(
      key: const ValueKey('macpool-detail-back'),
      kind: ButtonKind.quiet,
      label: widget.backLabel ?? s[S.myMachines],
      semanticLabel: widget.backLabel ?? s[S.backToList],
      icon: MacPoolIcons.arrowLeft,
      onPressed: widget.onBack,
    );
    final refresh = m.status == MachineListStatus.idle
        ? null
        : MachinesRefreshRow(machines: m, now: n);
    if (context.mpLayout.phone) {
      // The time goes under the way back when both do not fit.
      return Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [back, if (refresh != null) refresh],
      );
    }
    return Row(
      children: [
        back,
        const Spacer(),
        if (refresh != null) refresh,
      ],
    );
  }

  Widget _gone(BuildContext context) {
    final s = context.s;
    return EmptyStateBlock(
      key: const ValueKey('macpool-detail-gone'),
      icon: MacPoolIcons.monitor,
      title: s[S.orderGoneTitle],
      body: s[S.orderGoneBody],
      action: MpButton(
        label: s[S.backToList],
        icon: MacPoolIcons.arrowLeft,
        onPressed: widget.onBack,
      ),
    );
  }

  Widget _head(BuildContext context, MachineEntry entry, DateTime n) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final order = entry.order;
    final view = entry.view;
    final badge = machineBadge(s, entry, n);
    // The card's key fact, unless the note below says it already: then the
    // expiry, for a machine in use.
    final (String, Tone?)? fact;
    switch (view.status) {
      case MachineStatus.moving:
      case MachineStatus.onHold:
      case MachineStatus.reconfiguring:
        final e = order.expiresAt;
        fact = e == null
            ? null
            : (s.f(S.expiresOn, {'date': formatDate(s, e, n)}), null);
      case MachineStatus.queued:
      case MachineStatus.provisioning:
      case MachineStatus.history:
      case MachineStatus.unknownState:
      case MachineStatus.notAMachine:
        fact = null;
      default:
        fact = machineFact(s, entry, n);
    }
    final faded = view.status == MachineStatus.history ||
        view.status == MachineStatus.onHold;

    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              header: true,
              child: Text(machineName(s, order), style: text.title1),
            ),
            MpBadge(label: badge.$1, tone: badge.$2),
          ],
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(shortOrderNumber(order.id),
                style: text.mono(MacPoolMetrics.textFootnote,
                    color: t.textSecondary)),
            MpCopyButton(
                read: () => shortOrderNumber(order.id),
                label: s[S.copyOrderId]),
            if (fact != null)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(fact.$1,
                    style: text.footnote.copyWith(
                        color: fact.$2?.ink(t))),
              ),
          ],
        ),
      ],
    );

    Widget? connect;
    switch (widget.showConnect ? view.status : null) {
      case MachineStatus.canConnect:
        connect = MpButton(
          key: const ValueKey('macpool-detail-connect'),
          label: s[S.connect],
          icon: MacPoolIcons.monitorUp,
          minWidth: 108,
          onPressed: () => widget.onConnect(order),
        );
      case MachineStatus.moving:
      case MachineStatus.onHold:
      case MachineStatus.reconfiguring:
      case MachineStatus.noAccess:
        connect = MpButton(
          key: const ValueKey('macpool-detail-connect'),
          label: s[S.connect],
          icon: MacPoolIcons.monitorUp,
          minWidth: 108,
          onPressed: null,
        );
      default:
        connect = null;
    }

    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 600;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (wide) ...[
            MacMiniArt(width: 84, faded: faded),
            const SizedBox(width: 16),
          ],
          Expanded(child: title),
          if (connect != null) ...[const SizedBox(width: 12), connect],
        ],
      );
    });
  }

  // -----------------------------------------------------------------------
  // Connection area: why it cannot connect and what to do

  List<Widget> _notes(BuildContext context, MachineEntry entry, DateTime n) {
    final s = context.s;
    final order = entry.order;
    final view = entry.view;
    final notes = <Widget>[];

    void add(Tone tone, MacPoolIconData icon, String text,
        {List<Widget> actions = const []}) {
      notes.add(MpNote(tone: tone, icon: icon, actions: actions, child: Text(text)));
    }

    final traffic = order.rdHub?.traffic;
    notes.addAll(_purchaseNotes(context, entry));
    switch (view.status) {
      case MachineStatus.canConnect:
        break;
      case MachineStatus.trafficExhausted:
        final none = (traffic?.totalBytes ?? 0) <= 0;
        final buy = widget.purchases.offerFor(order.id).canBuy;
        add(
            Tone.warning,
            MacPoolIcons.triangleAlert,
            none
                ? (buy ? s[S.noteNoTraffic] : s[S.noteNoTrafficNoBuy])
                : (buy ? s[S.noteExhausted] : s[S.noteExhaustedNoBuy]));
      case MachineStatus.accelerationOff:
        add(Tone.info, MacPoolIcons.info,
            view.toggleEnabled ? s[S.noteAccelOff] : s[S.noteAccelOffLocked]);
      case MachineStatus.switchingOn:
        add(Tone.info, MacPoolIcons.clock3, s[S.noteSwitchingOn]);
      case MachineStatus.switchingOff:
        add(Tone.info, MacPoolIcons.clock3, s[S.noteSwitchingOff]);
      case MachineStatus.noAcceleration:
        add(Tone.info, MacPoolIcons.info, s[S.noteNoAccel]);
      case MachineStatus.moving:
        add(Tone.info, MacPoolIcons.lockKeyhole, s[S.noteMoving]);
      case MachineStatus.onHold:
        add(
            Tone.danger,
            MacPoolIcons.circleAlert,
            switch (order.holdReason) {
              HoldReason.machineUnenrolled => s[S.holdUnenrolled],
              HoldReason.reconfigureFailed => s[S.holdReconfigureFailed],
              _ => s[S.holdFact],
            });
      case MachineStatus.reconfiguring:
        add(Tone.info, MacPoolIcons.clock3,
            order.reinstalling ? s[S.noteReinstalling] : s[S.noteReconfiguring]);
      case MachineStatus.noAccess:
        add(Tone.info, MacPoolIcons.info, s[S.noteNoAccess]);
      case MachineStatus.queued:
        add(Tone.info, MacPoolIcons.clock3, s[S.noteQueued]);
      case MachineStatus.provisioning:
        add(Tone.info, MacPoolIcons.clock3, s[S.noteProvisioning]);
      case MachineStatus.history:
        final fact = machineFact(s, entry, n);
        if (fact != null) add(Tone.neutral, MacPoolIcons.info, fact.$1);
      case MachineStatus.unknownState:
      case MachineStatus.notAMachine:
        add(Tone.neutral, MacPoolIcons.info, s[S.unknownFact], actions: [
          _noteAction(context, s[S.openOnWeb], WebPaths.order(order.id)),
        ]);
    }

    // The term, for machines in use.
    if (order.state.hasMachine && !order.moving && !order.onHold) {
      String date(DateTime d) => formatDate(s, d, n);
      final ends = order.endsAt;
      if (ends != null) {
        add(Tone.warning, MacPoolIcons.clock3,
            s.f(S.noteEnding, {'date': date(ends), 'time': formatTime(ends)}));
      } else if (order.state == OrderState.grace) {
        final g = order.graceEndsAt ?? order.expiresAt;
        if (g != null) {
          add(Tone.warning, MacPoolIcons.clock3,
              s.f(S.noteGrace, {'date': date(g), 'time': formatTime(g)}),
              actions: [
                _noteAction(context, s[S.renew], WebPaths.renew(order.id)),
              ]);
        }
      } else if (isExpiringSoon(order, n)) {
        final e = order.expiresAt!;
        add(Tone.warning, MacPoolIcons.clock3,
            s.f(S.noteExpiring, {'date': date(e), 'time': formatTime(e)}),
            actions: [
              _noteAction(context, s[S.renew], WebPaths.renew(order.id)),
            ]);
      }
    }

    final failure = _failureNote(context, _Origin.notes);
    if (failure != null) notes.add(failure);
    return [
      if (notes.isNotEmpty)
        KeyedSubtree(
          key: const ValueKey('macpool-detail-notes'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < notes.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                notes[i],
              ],
            ],
          ),
        ),
    ];
  }

  /// A purchase under way or just confirmed, and an unpaid payment found
  /// in the order.
  List<Widget> _purchaseNotes(BuildContext context, MachineEntry entry) {
    final s = context.s;
    final order = entry.order;
    final purchases = widget.purchases;
    final p = purchases.purchase(order.id);
    final out = <Widget>[];
    if (p != null && p.inProgress) {
      out.add(MpNote(
        key: const ValueKey('macpool-detail-purchase'),
        tone: Tone.info,
        icon: MacPoolIcons.clock3,
        actions: [
          MpNoteAction(
            key: const ValueKey('macpool-detail-purchase-view'),
            label: s[S.view],
            trailingIcon: MacPoolIcons.arrowRight,
            onPressed: () => widget.onBuyTraffic(order),
          ),
        ],
        child: Text(s.f(S.purchaseWaitingNote,
            {'item': purchaseSize(p) ?? s[S.buyTitle]})),
      ));
    } else if (p != null && p.phase == PurchasePhase.confirmed) {
      out.add(MpNote(
        key: const ValueKey('macpool-detail-purchase'),
        tone: Tone.success,
        icon: MacPoolIcons.circleCheck,
        actions: [
          MpIconButton(
            icon: MacPoolIcons.x,
            label: s[S.dismiss],
            size: 24,
            iconSize: 14,
            color: context.mp.success,
            onPressed: () => purchases.dismiss(order.id),
          ),
        ],
        child: Text(s.f(S.purchaseConfirmedNote,
            {'item': purchaseSize(p) ?? s[S.buyTitle]})),
      ));
    }
    final pending = purchases.pendingPurchase(order.id);
    if (pending != null && (p == null || !p.inProgress)) {
      out.add(MpNote(
        key: const ValueKey('macpool-detail-unpaid'),
        tone: Tone.info,
        icon: MacPoolIcons.clock3,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.f(S.unpaidNoteShort, {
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
                  key: const ValueKey('macpool-detail-resume'),
                  label: s[S.continuePaying],
                  semanticLabel:
                      '${s[S.continuePaying]} (${s[S.opensInBrowser]})',
                  trailingIcon: MacPoolIcons.arrowUpRight,
                  onPressed: () {
                    unawaited(purchases.resume(order.id));
                    widget.onBuyTraffic(order);
                  },
                ),
                MpNoteAction(
                  key: const ValueKey('macpool-detail-start-new'),
                  label: s[S.startNew],
                  onPressed: () => widget.onBuyTraffic(order, fresh: true),
                ),
              ],
            ),
          ],
        ),
      ));
    }
    return out;
  }

  Widget _noteAction(BuildContext context, String label, String path) {
    final s = context.s;
    return MpNoteAction(
      label: label,
      semanticLabel: '$label (${s[S.opensInBrowser]})',
      trailingIcon: MacPoolIcons.arrowUpRight,
      onPressed: _stale ? null : () => _open(path, _Origin.notes),
    );
  }

  // -----------------------------------------------------------------------
  // The blocks

  Widget _body(BuildContext context, MachineEntry entry, DateTime n) {
    final order = entry.order;
    final view = entry.view;
    final access = order.usableAccess;
    // The acceleration panel and the other tools stay on the left, in this
    // order (switching on is the recommended way, so it comes first); the
    // Mac's login on the right. The rental facts and the device go to the
    // column that is shorter so far, by a rough weight per block.
    final acceleration =
        view.showToggle ? _acceleration(context, entry, n) : null;
    final tools = view.otherTools != OtherTools.none && access != null
        ? KeyedSubtree(
            key: _toolsKey,
            child: _otherTools(context, view.otherTools, access),
          )
        : null;
    final login = access != null ? _macLogin(context, access) : null;
    final rental = _rental(context, entry, n);
    final presence = order.presence;
    final device = order.state.hasMachine && presence != null
        ? _device(context, presence, n)
        : null;
    final ops = _operations(context, entry);

    Widget column(List<Widget> items) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(height: 16),
              items[i],
            ],
          ],
        );

    // A phone: one column in the order of use (acceleration, the other
    // tools, the Mac's login, then the rental and the device).
    if (context.mpLayout.phone) {
      return column([
        if (acceleration != null) acceleration,
        if (tools != null) tools,
        if (login != null) login,
        rental,
        if (device != null) device,
        ops,
      ]);
    }

    final left = <Widget>[];
    final right = <Widget>[];
    var leftWeight = 0, rightWeight = 0;

    if (acceleration != null) {
      left.add(acceleration);
      leftWeight += 3;
    }
    if (tools != null) {
      left.add(tools);
      leftWeight += view.otherTools == OtherTools.uuOnly ? 3 : 5;
    }
    if (login != null) {
      right.add(login);
      rightWeight += 2;
    }
    void place(Widget block, int weight) {
      if (leftWeight <= rightWeight) {
        left.add(block);
        leftWeight += weight;
      } else {
        right.add(block);
        rightWeight += weight;
      }
    }

    place(rental, 3);
    if (device != null) place(device, 1);

    return LayoutBuilder(builder: (context, c) {
      final two = c.maxWidth > 740 && right.isNotEmpty;
      return column([
        if (two)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: column(left)),
              const SizedBox(width: 16),
              Expanded(child: column(right)),
            ],
          )
        else
          column([...left, ...right]),
        ops,
      ]);
    });
  }

  // Acceleration ----------------------------------------------------------

  Widget _acceleration(BuildContext context, MachineEntry entry, DateTime n) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final order = entry.order;
    final view = entry.view;
    final hub = order.rdHub;
    final traffic = hub?.traffic;
    final progress = widget.machines.acceleration(order.id);
    final busy = progress?.inProgress ?? false;
    final on = busy ? progress!.targetOn : (hub?.on ?? false);
    final enabled = view.toggleEnabled && !_stale && !busy;
    final canBuy = canBuyTrafficFor(widget.machines, entry);
    final children = <Widget>[];

    Widget sub(String label, {Color? color}) => Text(label,
        style: text.footnote.copyWith(color: color ?? t.textSecondary));

    Widget spinnerLine(String label) => Row(
          children: [
            MpSpinner(size: 16, color: t.accent),
            const SizedBox(width: 8),
            Expanded(
                child: Text(label,
                    style: text.callout.copyWith(color: t.accent))),
          ],
        );

    Widget quota(RdTraffic tr, Tone? tone) {
      final color = tone?.ink(t) ?? t.text;
      return Column(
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
                    text: formatBytes(tr.remainingBytes),
                    style: text.title3.copyWith(color: color),
                  ),
                ]),
                style: text.callout.copyWith(color: color),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: sub(s.f(S.usedOfTotal, {
                  'used': formatBytes(tr.usedBytes),
                  'total': formatBytes(tr.totalBytes),
                })),
              ),
            ],
          ),
          const SizedBox(height: 8),
          MpMeter(
            height: 8,
            fraction: tr.totalBytes <= 0 ? 1 : tr.usedBytes / tr.totalBytes,
            tone: tone,
          ),
        ],
      );
    }

    List<Widget> trafficFacts(RdTraffic tr) => [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (tr.giftBytes > 0)
                sub(s.f(S.giftIncluded, {'gift': formatBytes(tr.giftBytes)})),
              if (tr.asOf != null)
                sub(s.f(
                    S.trafficAsOf, {'time': formatMoment(s, tr.asOf!, n)})),
            ],
          ),
        ];

    switch (view.status) {
      case MachineStatus.canConnect:
        if (traffic == null) {
          children.add(sub(s[S.unmetered]));
        } else {
          final low = traffic.totalBytes > 0 &&
              traffic.remainingBytes < traffic.totalBytes * kLowTrafficShare;
          if (low) {
            children.add(Text(s[S.trafficLow],
                style: text.callout.copyWith(color: t.warning)));
          }
          children.add(quota(traffic, low ? Tone.warning : null));
          children.addAll(trafficFacts(traffic));
        }
      case MachineStatus.trafficExhausted:
        if (traffic == null || traffic.totalBytes <= 0) {
          children.add(Text(s[S.trafficNone],
              style: text.callout.copyWith(color: t.warning)));
        } else {
          children.add(Text(s[S.trafficExhausted],
              style: text.callout.copyWith(color: t.danger)));
          children.add(quota(traffic, Tone.danger));
          children.addAll(trafficFacts(traffic));
        }
      case MachineStatus.accelerationOff:
        children.add(Text(s[S.accelOffIntro],
            style: text.callout.copyWith(color: t.textSecondary)));
        final kind = accelerationConfirmOf(order, on: true, canBuy: canBuy);
        final (Tone, String) offer = switch (kind) {
          AccelerationConfirmKind.onGift => (
              Tone.info,
              s.f(S.giftOnFirst, {'gb': hub?.giftGb ?? 0})
            ),
          AccelerationConfirmKind.onRemaining => (
              Tone.info,
              s.f(S.remainingKeep,
                  {'remaining': formatBytes(traffic?.remainingBytes ?? 0)})
            ),
          AccelerationConfirmKind.onUnmetered => (Tone.info, s[S.unmetered]),
          _ => (Tone.warning, traffic == null ? s[S.noGift] : s[S.zeroLeft]),
        };
        children.add(MpNote(
          tone: offer.$1,
          icon: offer.$1 == Tone.warning
              ? MacPoolIcons.triangleAlert
              : MacPoolIcons.info,
          child: Text(offer.$2),
        ));
        children.add(Align(
          alignment: Alignment.centerRight,
          child: MpButton(
            key: ValueKey('macpool-detail-turn-on-${order.id}'),
            kind: ButtonKind.soft,
            label: s[S.turnOnAction],
            icon: MacPoolIcons.zap,
            onPressed:
                enabled ? () => widget.onToggleAcceleration(order, true) : null,
          ),
        ));
      case MachineStatus.switchingOn:
        if (!busy) {
          children.add(spinnerLine(s[S.switchingOnHint]));
          children.add(sub(s[S.switchUsually]));
        }
      case MachineStatus.switchingOff:
        if (!busy) {
          children.add(spinnerLine(s[S.switchingOffHint]));
          children.add(sub(s[S.switchUsually]));
        }
      default:
        break;
    }

    // Buying, where the acceleration is on and metered.
    final metered = (hub?.on ?? false) &&
        traffic != null &&
        (view.status == MachineStatus.canConnect ||
            view.status == MachineStatus.trafficExhausted);
    final exhaustedNone = view.status == MachineStatus.trafficExhausted;
    final buyEntry = buyEntryOf(widget.purchases.offerFor(order.id), entry);
    if ((metered || exhaustedNone) && buyEntry.visible) {
      final block = buyEntry.block;
      children.add(const MpSeparator());
      children.add(Wrap(
        key: const ValueKey('macpool-detail-buy-row'),
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          if (block != null)
            sub(blockShortText(s, block))
          else
            const SizedBox.shrink(),
          MpButton(
            key: ValueKey('macpool-detail-buy-${order.id}'),
            // The main action once the traffic is used up.
            kind: buyEntry.emphasised ? ButtonKind.primary : ButtonKind.soft,
            size: ButtonSize.small,
            label: s[S.buyTraffic],
            icon: MacPoolIcons.shoppingBag,
            onPressed:
                buyEntry.enabled ? () => widget.onBuyTraffic(order) : null,
          ),
        ],
      ));
    }

    // A switch started from this client.
    final p = progress;
    if (p != null) {
      final dismiss = MpIconButton(
        icon: MacPoolIcons.x,
        label: s[S.dismiss],
        size: 24,
        iconSize: 14,
        color: t.textSecondary,
        onPressed: () => widget.machines.dismissAcceleration(order.id),
      );
      final Widget line = switch (p.phase) {
        AccelerationPhase.requesting || AccelerationPhase.waiting => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              spinnerLine(p.targetOn ? s[S.turningOn] : s[S.turningOff]),
              const SizedBox(height: 4),
              sub(s[S.switchUsually]),
            ],
          ),
        AccelerationPhase.timedOut => MpNote(
            tone: Tone.warning,
            icon: MacPoolIcons.clock3,
            actions: [dismiss],
            child: Text(s[S.switchTimedOut])),
        AccelerationPhase.failed => MpNote(
            tone: Tone.danger,
            icon: MacPoolIcons.circleAlert,
            actions: [dismiss],
            child: Text(accelerationErrorText(s, p.error))),
        AccelerationPhase.settled => MpNote(
            tone: Tone.success,
            icon: MacPoolIcons.circleCheck,
            actions: [dismiss],
            child: Text(p.targetOn ? s[S.settledOn] : s[S.settledOff])),
        AccelerationPhase.changedElsewhere => MpNote(
            tone: Tone.neutral,
            icon: MacPoolIcons.info,
            actions: [dismiss],
            child: Text(s[S.switchChangedElsewhere])),
      };
      children.add(KeyedSubtree(
          key: const ValueKey('macpool-detail-progress'), child: line));
    }

    if (_stale) {
      children.add(MpNote(
        key: const ValueKey('macpool-detail-accel-stale'),
        tone: Tone.warning,
        icon: MacPoolIcons.cloudOff,
        child: Text(s[S.accelStaleDetail]),
      ));
    } else if (!view.toggleEnabled) {
      children.add(sub(refusalText(s, hub?.refusal)));
    }

    return KeyedSubtree(
      key: const ValueKey('macpool-detail-acceleration'),
      child: MpBlock(
        title: s[S.accelTitle],
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(on ? s[S.accelStateOn] : s[S.accelStateOff],
                style: text.footnote.copyWith(
                    color: enabled ? t.text : t.textSecondary)),
            const SizedBox(width: 8),
            MpSwitch(
              key: ValueKey('macpool-detail-accel-${order.id}'),
              value: on,
              label: s[S.accelTitle],
              tooltip: _stale
                  ? s[S.accelStale]
                  : !view.toggleEnabled
                      ? s[S.accelUnavailableNow]
                      : null,
              onChanged: enabled
                  ? (v) => widget.onToggleAcceleration(order, v)
                  : null,
            ),
          ],
        ),
        children: children,
      ),
    );
  }

  // Other tools -----------------------------------------------------------

  Widget _otherTools(BuildContext context, OtherTools tools, Access access) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;

    Widget group({
      required Key key,
      required String name,
      required String download,
      required String? url,
      required List<Widget> rows,
      required String hint,
    }) =>
        Column(
          key: key,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(name,
                    style: text.callout.copyWith(
                        fontWeight: MacPoolMetrics.weightSemibold)),
                if (url != null)
                  MpButton(
                    kind: ButtonKind.text,
                    label: download,
                    semanticLabel: '$download (${s[S.opensInBrowser]})',
                    trailingIcon: MacPoolIcons.arrowUpRight,
                    onPressed: () => widget.onOpenDownload(url),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            MpRows(children: rows),
            const SizedBox(height: 8),
            mpParagraph(context, hint, style: text.footnote),
          ],
        );

    final uuCode = access.uuDeviceCode;
    final password = access.remotePassword;
    final rdId = access.rustdeskId;
    return KeyedSubtree(
      key: const ValueKey('macpool-other-tools'),
      child: MpBlock(
        title: s[S.useOtherTool],
        children: [
          mpParagraph(
              context,
              tools == OtherTools.uuOnly
                  ? '${s[S.otherToolsIntro]} ${s[S.otherToolsUuOnlyHint]}'
                  : s[S.otherToolsIntro],
              style: text.footnote.copyWith(color: t.textSecondary)),
          group(
            key: const ValueKey('macpool-tool-uu'),
            name: s[S.uuRemote],
            download: s[S.downloadUu],
            url: widget.toolDownloads['uu'],
            rows: [
              if (uuCode != null)
                MpCredentialRow(label: s[S.deviceCode], value: uuCode),
              if (password != null)
                MpCredentialRow(
                    label: s[S.permanentPassword],
                    value: password,
                    secret: true),
            ],
            hint: s[S.uuHint],
          ),
          if (tools == OtherTools.uuAndRustDesk) ...[
            const MpSeparator(),
            group(
              key: const ValueKey('macpool-tool-rustdesk'),
              name: s[S.officialRustDesk],
              download: s[S.downloadRustDesk],
              url: widget.toolDownloads['rustdesk'],
              rows: [
                if (rdId != null)
                  MpCredentialRow(label: s[S.remoteId], value: rdId),
                if (password != null)
                  MpCredentialRow(
                      label: s[S.permanentPassword],
                      value: password,
                      secret: true),
              ],
              hint: s[S.rustdeskHint],
            ),
          ],
        ],
      ),
    );
  }

  Widget _macLogin(BuildContext context, Access access) {
    final s = context.s;
    final user = access.username;
    final password = access.password;
    return KeyedSubtree(
      key: const ValueKey('macpool-mac-login'),
      child: MpBlock(
        title: s[S.macLogin],
        children: [
          MpRows(children: [
            if (user != null) MpCredentialRow(label: s[S.macUser], value: user),
            if (password != null)
              MpCredentialRow(
                  label: s[S.macPassword], value: password, secret: true),
          ]),
          mpParagraph(context, s[S.macLoginHint],
              style: context.mpText.footnote),
        ],
      ),
    );
  }

  // Rental and device -------------------------------------------------------

  Widget _rental(BuildContext context, MachineEntry entry, DateTime n) {
    final s = context.s;
    final order = entry.order;
    String moment(DateTime d) => '${formatDate(s, d, n)} ${formatTime(d)}';
    final canRenew = order.state.hasMachine &&
        order.endsAt == null &&
        !order.moving &&
        !order.onHold;
    final renewPath = WebPaths.renew(order.id);
    final facts = <Widget>[
      MpFactRow(label: s[S.factPlan], value: machineName(s, order)),
      if (order.termUnit != TermUnit.other)
        MpFactRow(
            label: s[S.factTerm],
            value: order.termUnit == TermUnit.week
                ? s[S.termWeek]
                : s[S.termMonth]),
      if (order.expiresAt != null)
        MpFactRow(label: s[S.factExpires], value: moment(order.expiresAt!)),
      if (order.graceEndsAt != null)
        MpFactRow(
            label: s[S.factGraceEnds],
            value: moment(order.graceEndsAt!),
            tone: order.state == OrderState.grace ? Tone.warning : null),
      if (order.endsAt != null)
        MpFactRow(
            label: s[S.factEndsAt],
            value: moment(order.endsAt!),
            tone: Tone.warning),
      MpFactRow(
          label: s[S.factOrdered], value: formatDate(s, order.createdAt, n)),
    ];
    final failure = _failureNote(context, _Origin.rental);
    return KeyedSubtree(
      key: const ValueKey('macpool-detail-rental'),
      child: MpBlock(
        title: s[S.rentalTitle],
        trailing: canRenew
            ? MpButton(
                key: const ValueKey('macpool-op-renew'),
                kind: ButtonKind.secondary,
                size: ButtonSize.small,
                label: s[S.renew],
                semanticLabel: '${s[S.renew]} (${s[S.opensInBrowser]})',
                trailingIcon: MacPoolIcons.arrowUpRight,
                busy: widget.links.pendingPath == renewPath,
                onPressed:
                    _stale ? null : () => _open(renewPath, _Origin.rental),
              )
            : null,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < facts.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                facts[i],
              ],
            ],
          ),
          if (failure != null) failure,
        ],
      ),
    );
  }

  Widget _device(BuildContext context, Presence presence, DateTime n) {
    final s = context.s;
    final (String label, Tone tone) = switch (presence.state) {
      PresenceState.online || PresenceState.seen => (
          s[S.presenceOnline],
          Tone.success
        ),
      PresenceState.maybeOffline => (s[S.presenceMaybeOffline], Tone.warning),
      _ => (s[S.presenceUnknown], Tone.neutral),
    };
    final seen = presence.lastSeenAt;
    return KeyedSubtree(
      key: const ValueKey('macpool-detail-device'),
      child: MpBlock(
        title: s[S.deviceTitle],
        trailing: MpBadge(label: label, tone: tone),
        children: [
          if (seen != null)
            MpFactRow(label: s[S.factLastSeen], value: formatAgo(s, seen, n)),
        ],
      ),
    );
  }

  // Portal pages -------------------------------------------------------------

  /// The portal pages offered for [entry]: only pages the portal documents,
  /// and only where they make sense for the order's state.
  List<_PortalOp> _opsFor(MacPoolStrings s, MachineEntry entry) {
    final id = entry.id;
    final order = _PortalOp('order', s[S.opOrder], WebPaths.order(id));
    const billing = _PortalOp('billing', '', WebPaths.billing);
    const devices = _PortalOp('devices', '', WebPaths.devices);
    _PortalOp named(_PortalOp op, S label) =>
        _PortalOp(op.id, s[label], op.path, danger: op.danger);
    switch (entry.view.status) {
      case MachineStatus.canConnect:
      case MachineStatus.trafficExhausted:
      case MachineStatus.accelerationOff:
      case MachineStatus.switchingOn:
      case MachineStatus.switchingOff:
      case MachineStatus.noAcceleration:
      case MachineStatus.noAccess:
        return [
          order,
          _PortalOp('software', s[S.opSoftware], WebPaths.software(id)),
          _PortalOp('ssh-key', s[S.opSshKey], WebPaths.sshKey(id)),
          _PortalOp('vpn-key', s[S.opVpnKey], WebPaths.vpnKey(id)),
          _PortalOp('egress', s[S.opEgress], WebPaths.egress(id)),
          named(billing, S.opBilling),
          named(devices, S.opDevices),
          _PortalOp('reinstall', s[S.opReinstall], WebPaths.reinstall(id),
              danger: true),
          _PortalOp('end', s[S.opEnd], WebPaths.end(id), danger: true),
        ];
      case MachineStatus.onHold:
      case MachineStatus.reconfiguring:
        return [order, named(billing, S.opBilling), named(devices, S.opDevices)];
      case MachineStatus.queued:
        return [
          order,
          _PortalOp('end', s[S.opLeaveQueue], WebPaths.end(id), danger: true),
        ];
      case MachineStatus.history:
        return [order, named(billing, S.opBilling)];
      case MachineStatus.provisioning:
      case MachineStatus.unknownState:
      case MachineStatus.notAMachine:
        return [order];
      case MachineStatus.moving:
        return const [];
    }
  }

  Widget _operations(BuildContext context, MachineEntry entry) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final ops = _opsFor(s, entry);
    final failure = _failureNote(context, _Origin.operations);
    return KeyedSubtree(
      key: const ValueKey('macpool-detail-operations'),
      child: MpBlock(
        title: s[S.opsTitle],
        trailing: Text(s[S.opsOpensIn], style: text.footnote),
        children: [
          if (ops.isEmpty)
            Text(s[S.opsMoving],
                style: text.callout.copyWith(color: t.textSecondary))
          else
            Wrap(
              spacing: 20,
              runSpacing: 4,
              children: [
                for (final op in ops)
                  MpButton(
                    key: ValueKey('macpool-op-${op.id}'),
                    kind: ButtonKind.text,
                    danger: op.danger,
                    label: op.label,
                    semanticLabel: '${op.label} (${s[S.opensInBrowser]})',
                    trailingIcon: MacPoolIcons.arrowUpRight,
                    busy: widget.links.pendingPath == op.path,
                    onPressed: _stale
                        ? null
                        : () => _open(op.path, _Origin.operations),
                  ),
              ],
            ),
          if (_stale && ops.isNotEmpty)
            Text(s[S.opsStale],
                key: const ValueKey('macpool-ops-stale'),
                style: text.footnote.copyWith(color: t.warning)),
          if (failure != null) failure,
        ],
      ),
    );
  }

  Future<void> _open(String path, _Origin origin) =>
      _portal.open(path, origin);

  Widget? _failureNote(BuildContext context, _Origin origin) =>
      _portal.noteFor(origin);
}
