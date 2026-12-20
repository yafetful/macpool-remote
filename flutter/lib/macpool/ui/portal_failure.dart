import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'icons.dart';
import 'strings.dart';
import 'widgets.dart';

// A portal page that could not be opened (PortalLinks' typed failures):
// the plain address to copy, or "open without signing in".

/// Whether [r] is shown as a failure ([PortalFailureNote]).
bool isPortalFailure(PortalOpenResult r) => switch (r.outcome) {
      PortalOpenOutcome.browserFailed ||
      PortalOpenOutcome.offline ||
      PortalOpenOutcome.rejected =>
        true,
      _ => false,
    };

/// Says why a portal page did not open and what can be done instead.
class PortalFailureNote extends StatelessWidget {
  const PortalFailureNote({
    super.key = const ValueKey('macpool-portal-failure'),
    required this.result,
    required this.onOpenWithoutSignIn,
    required this.onDismiss,
  });

  final PortalOpenResult result;
  final VoidCallback onOpenWithoutSignIn;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final r = result;
    final s = context.s;
    final dismiss = MpIconButton(
      icon: MacPoolIcons.x,
      label: s[S.dismiss],
      size: 24,
      iconSize: 14,
      color: DefaultTextStyle.of(context).style.color,
      onPressed: onDismiss,
    );
    switch (r.outcome) {
      case PortalOpenOutcome.browserFailed:
        final url = r.pageUrl;
        if (url == null) return const SizedBox.shrink();
        return MpOpenFailedNote(url: url);
      case PortalOpenOutcome.offline:
      case PortalOpenOutcome.rejected:
        final fallback = r.fallbackAvailable;
        return MpNote(
          tone: Tone.warning,
          icon: MacPoolIcons.cloudOff,
          actions: [
            if (fallback)
              MpNoteAction(
                key: const ValueKey('macpool-open-without-sign-in'),
                label: s[S.openWithoutSignIn],
                semanticLabel:
                    '${s[S.openWithoutSignIn]} (${s[S.opensInBrowser]})',
                trailingIcon: MacPoolIcons.arrowUpRight,
                onPressed: onOpenWithoutSignIn,
              ),
            dismiss,
          ],
          child: Text(!fallback
              ? s[S.portalInvalid]
              : r.outcome == PortalOpenOutcome.offline
                  ? s[S.portalOffline]
                  : s[S.portalRejected]),
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

/// Opens portal pages for a page's state and remembers the last failure
/// and where it came from (a tag), for a [PortalFailureNote] there.
class PortalOpenTracker<T> {
  PortalOpenTracker(this.links, this.onChanged);

  final PortalLinks links;

  /// Called when [failure] changes (e.g. `setState`).
  final VoidCallback onChanged;

  (T, PortalOpenResult)? _failure;

  /// The last failure and its tag.
  (T, PortalOpenResult)? get failure => _failure;

  bool _disposed = false;
  void dispose() => _disposed = true;

  Future<void> open(String path, T tag) async {
    _set(null);
    final r = await links.open(path);
    if (_disposed) return;
    _set(isPortalFailure(r) ? (tag, r) : null);
  }

  Future<void> openWithoutSignIn(String path, T tag) async {
    _set(null);
    final r = await links.openWithoutSignIn(path);
    if (_disposed) return;
    _set(isPortalFailure(r) ? (tag, r) : null);
  }

  void clear() => _set(null);

  void _set((T, PortalOpenResult)? f) {
    if (_disposed) return;
    _failure = f;
    onChanged();
  }

  /// The note for [tag], or null.
  Widget? noteFor(T tag) {
    final f = _failure;
    if (f == null || f.$1 != tag) return null;
    return PortalFailureNote(
      result: f.$2,
      onOpenWithoutSignIn: () => openWithoutSignIn(f.$2.path, tag),
      onDismiss: clear,
    );
  }
}
