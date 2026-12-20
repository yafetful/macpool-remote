import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'format.dart';
import 'icons.dart';
import 'layout.dart';
import 'machine_card.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

// "My machines" (design B1): page head, notes, the stale banner, the
// cards, current machines first and ended ones after them, and the quiet
// "connect with a device code" entry at the foot (design B9).

class MachineListPage extends StatelessWidget {
  const MachineListPage({
    super.key,
    required this.machines,
    required this.now,
    required this.onConnect,
    required this.onUseOtherTool,
    required this.onToggleAcceleration,
    required this.onOpenPortal,
    this.purchases,
    this.onOpenDetails,
    this.onBuyTraffic,
    this.onConnectByCode,
    this.notices = const [],
  });

  final MachinesController machines;
  final DateTime Function() now;
  final OrderCallback onConnect;
  final OrderCallback onUseOtherTool;
  final AccelerationCallback onToggleAcceleration;
  final VoidCallback onOpenPortal;

  /// What can be bought per machine. Null: no buying entries.
  final TrafficPurchaseController? purchases;

  /// Opens the machine's detail page. Null: no details entry.
  final OrderCallback? onOpenDetails;
  final OrderCallback? onBuyTraffic;

  /// "Connect with a device code", a quiet entry under the list. Null: not
  /// offered.
  final VoidCallback? onConnectByCode;

  /// Notes from the shell (update available, account), shown under the
  /// page head.
  final List<Widget> notices;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([machines, purchases]),
      builder: (context, _) {
        final m = machines;
        final n = now();
        final children = <Widget>[
          _head(context, m, n),
          for (final notice in notices) notice,
          if (m.status == MachineListStatus.ready && m.isStale)
            MachinesStaleBanner(machines: m, now: n),
          ..._body(context, m, n),
          if (onConnectByCode != null &&
              (m.status == MachineListStatus.ready ||
                  m.status == MachineListStatus.failed))
            Align(
              alignment: Alignment.centerLeft,
              child: MpButton(
                key: const ValueKey('macpool-connect-by-code'),
                kind: ButtonKind.quiet,
                label: context.s[S.codeTitle],
                onPressed: onConnectByCode,
              ),
            ),
        ];
        return Column(
          key: const ValueKey('macpool-machine-list'),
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

  Widget _head(BuildContext context, MachinesController m, DateTime n) {
    final s = context.s;
    final text = context.mpText;
    final ready = m.status == MachineListStatus.ready;
    String counts;
    if (ready) {
      var queued = 0, active = 0;
      for (final e in m.current) {
        if (e.view.status == MachineStatus.queued ||
            e.view.status == MachineStatus.provisioning) {
          queued++;
        } else {
          active++;
        }
      }
      counts = s.f(S.countsLine,
          {'active': active, 'queued': queued, 'ended': m.history.length});
    } else {
      counts = s.f(S.countsLine, {'active': '–', 'queued': '–', 'ended': '–'});
    }

    final refreshRow = m.status == MachineListStatus.idle
        ? null
        : MachinesRefreshRow(machines: m, now: n);

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 12,
      spacing: 16,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
                header: true,
                child: Text(s[S.myMachines], style: text.title1)),
            const SizedBox(height: 4),
            Text(counts, style: text.footnote),
          ],
        ),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (refreshRow != null) refreshRow,
            MpButton(
              kind: ButtonKind.secondary,
              label: s[S.rentAMac],
              semanticLabel: '${s[S.rentAMac]} (${s[S.opensInBrowser]})',
              icon: MacPoolIcons.plus,
              trailingIcon: MacPoolIcons.arrowUpRight,
              onPressed: onOpenPortal,
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _body(BuildContext context, MachinesController m, DateTime n) {
    final s = context.s;
    switch (m.status) {
      case MachineListStatus.idle:
        return const [];
      case MachineListStatus.loading:
        return [
          Semantics(
            label: s[S.loadingMachines],
            child: _Grid(
              equalHeights: false,
              children: List.generate(4, (_) => const MpSkeletonCard()),
            ),
          ),
        ];
      case MachineListStatus.failed:
        final kind = m.lastFailure?.kind;
        return [
          EmptyStateBlock(
            key: const ValueKey('macpool-load-failed'),
            icon: MacPoolIcons.cloudOff,
            title: s[S.errorTitle],
            body: switch (kind) {
              ApiFailureKind.network => s[S.errorNetwork],
              ApiFailureKind.serviceUnavailable => s[S.errorService],
              _ => s[S.errorOther],
            },
            action: MpButton(
              label: s[S.retryNow],
              icon: MacPoolIcons.refreshCw,
              busy: m.refreshing,
              onPressed: () => m.refresh(),
            ),
          ),
        ];
      case MachineListStatus.ready:
        final current = m.current;
        final history = m.history;
        if (current.isEmpty && history.isEmpty) {
          return [
            EmptyStateBlock(
              key: const ValueKey('macpool-empty'),
              icon: MacPoolIcons.monitor,
              title: s[S.emptyTitle],
              body: s[S.emptyBody],
              action: MpButton(
                label: s[S.choosePlan],
                semanticLabel: '${s[S.choosePlan]} (${s[S.opensInBrowser]})',
                trailingIcon: MacPoolIcons.arrowUpRight,
                onPressed: onOpenPortal,
              ),
            ),
          ];
        }
        String? firstConnectable;
        for (final e in current) {
          if (e.view.canConnect) {
            firstConnectable = e.id;
            break;
          }
        }
        Widget card(MachineEntry e) => MachineCard(
              entry: e,
              now: n,
              stale: m.isStale,
              progress: m.acceleration(e.id),
              onDismissProgress: () => m.dismissAcceleration(e.id),
              primaryConnect: e.id == firstConnectable,
              offer: purchases?.offerFor(e.id),
              onConnect: onConnect,
              onUseOtherTool: onUseOtherTool,
              onToggleAcceleration: onToggleAcceleration,
              onBuyTraffic: onBuyTraffic,
              onOpenDetails: onOpenDetails,
            );
        return [
          if (current.isNotEmpty) _Grid(children: [for (final e in current) card(e)]),
          if (history.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                header: true,
                child: Text(s[S.historyHeading],
                    key: const ValueKey('macpool-history-heading'),
                    style: context.mpText.headline),
              ),
            ),
            _Grid(children: [for (final e in history) card(e)]),
          ],
        ];
    }
  }
}

/// Two columns of cards with equal heights per row; one column when the
/// content area is narrow.
class _Grid extends StatelessWidget {
  const _Grid({required this.children, this.equalHeights = true});

  final List<Widget> children;
  final bool equalHeights;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final columns = c.maxWidth <= MacPoolMetrics.oneColumnBelow ? 1 : 2;
      final rows = <Widget>[];
      for (var i = 0; i < children.length; i += columns) {
        if (columns == 1) {
          rows.add(children[i]);
          continue;
        }
        final row = Row(
          crossAxisAlignment: equalHeights
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.start,
          children: [
            Expanded(child: children[i]),
            const SizedBox(width: 16),
            Expanded(
                child: i + 1 < children.length
                    ? children[i + 1]
                    : const SizedBox.shrink()),
          ],
        );
        rows.add(equalHeights ? IntrinsicHeight(child: row) : row);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 16),
            rows[i],
          ],
        ],
      );
    });
  }
}

/// `.empty`: a large centred block with an emblem, a title, a text and an
/// action.
class EmptyStateBlock extends StatelessWidget {
  const EmptyStateBlock({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    required this.action,
  });

  final MacPoolIconData icon;
  final String title;
  final String body;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final text = context.mpText;
    return Container(
      constraints: const BoxConstraints(minHeight: 312),
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(MacPoolMetrics.radius2xl),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: t.fill, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: MacPoolIcon(icon, size: 32, color: t.textSecondary),
          ),
          const SizedBox(height: 12),
          Text(title, textAlign: TextAlign.center, style: text.title3),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 12),
            mpParagraph(context, body,
                textAlign: TextAlign.center,
                style: text.callout.copyWith(color: t.textSecondary)),
          ],
          const SizedBox(height: 12 + 8),
          action,
        ],
      ),
    );
  }
}

/// "Updated 2 minutes ago" and the refresh button (the list's head, the
/// detail page's top bar).
class MachinesRefreshRow extends StatelessWidget {
  const MachinesRefreshRow(
      {super.key, required this.machines, required this.now});

  final MachinesController machines;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final m = machines;
    final last = m.lastSuccessAt;
    final failing = m.isStale && m.lastFailure != null;
    final label = last == null
        ? null
        : s.f(m.isStale ? S.lastUpdatedAgo : S.updatedAgo,
            {'ago': formatAgo(s, last, now)});
    final phone = context.mpLayout.phone;
    final labelText = label == null
        ? null
        : Text(label,
            key: const ValueKey('macpool-updated'),
            style: context.mpText.footnote);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // A phone: the time wraps rather than overflow (the row is given a
        // bounded width there).
        if (labelText != null)
          if (phone) Flexible(child: labelText) else labelText,
        const SizedBox(width: 4),
        MpIconButton(
          key: const ValueKey('macpool-refresh'),
          icon: MacPoolIcons.refreshCw,
          label: m.refreshing
              ? s[S.refreshing]
              : failing
                  ? s[S.retrying]
                  : s[S.refresh],
          busy: m.refreshing,
          // While the portal cannot be reached the list retries on its own;
          // the button shows that instead of offering a refresh.
          onPressed: failing || m.refreshing ? null : () => m.refresh(),
        ),
      ],
    );
  }
}

/// The list is not from the last read: when it was read and why it could
/// not be read since.
class MachinesStaleBanner extends StatelessWidget {
  const MachinesStaleBanner(
      {super.key, required this.machines, required this.now});

  final MachinesController machines;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final last = machines.lastSuccessAt;
    final failure = machines.lastFailure;
    final time = last == null ? '–' : formatMoment(s, last, now);
    final title = failure == null
        ? s.f(S.staleCachedTitle, {'time': time})
        : s.f(S.staleTitle, {'time': time});
    final reason = failure == null
        ? null
        : switch (failure.kind) {
            ApiFailureKind.network => s[S.staleNetwork],
            ApiFailureKind.serviceUnavailable => s[S.staleService],
            _ => s[S.staleOther],
          };
    final text = context.mpText;
    return KeyedSubtree(
      key: const ValueKey('macpool-stale-banner'),
      child: MpNote(
        tone: failure == null ? Tone.info : Tone.warning,
        icon: failure == null ? MacPoolIcons.info : MacPoolIcons.triangleAlert,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: text.footnote.copyWith(
                    color: DefaultTextStyle.of(context).style.color,
                    fontWeight: MacPoolMetrics.weightSemibold)),
            if (reason != null) Text(reason),
          ],
        ),
      ),
    );
  }
}
