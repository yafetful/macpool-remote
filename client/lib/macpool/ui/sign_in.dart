import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'art.dart';
import 'format.dart';
import 'icons.dart';
import 'menus.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

// Sign-in (design A2, changed): sign-in happens in the browser. The screen
// has two actions, "Sign in" and "Create account"; then a waiting view with
// the confirmation code.

class SignInScreen extends StatelessWidget {
  const SignInScreen({
    super.key,
    required this.session,
    required this.language,
    required this.onLanguageChanged,
    this.now = DateTime.now,
    this.topInset = 0,
    this.onNetworkSettings,
  });

  final SessionController session;
  final MacPoolLanguage language;
  final ValueChanged<MacPoolLanguage> onLanguageChanged;
  final DateTime Function() now;
  final double topInset;

  /// Proxy settings. Null: shown as not available yet.
  final VoidCallback? onNetworkSettings;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final signIn = session.signIn;
    final waiting = signIn != null && signIn.phase == SignInPhase.waiting;
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight),
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, 16 + topInset, 24, 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const MacPoolLogo(width: 180),
                const SizedBox(height: 20),
                Container(
                  width: 416,
                  padding: const EdgeInsets.all(32),
                  decoration: BoxDecoration(
                    color: context.mp.surface,
                    borderRadius:
                        BorderRadius.circular(MacPoolMetrics.radius2xl),
                  ),
                  child: waiting
                      ? _WaitingBox(
                          session: session, state: signIn, now: now)
                      : _StartBox(session: session, state: signIn),
                ),
                const SizedBox(height: 20),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 24,
                  children: [
                    LanguagePicker(
                        language: language, onChanged: onLanguageChanged),
                    MpButton(
                      kind: ButtonKind.quiet,
                      label: s[S.networkSettings],
                      icon: MacPoolIcons.settings2,
                      tooltip: onNetworkSettings == null
                          ? s[S.notAvailableYet]
                          : null,
                      onPressed: onNetworkSettings,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The note shown above the two actions, or null.
(Tone, MacPoolIconData, String)? _noteFor(
    MacPoolStrings s, SessionController session, SignInState? state) {
  switch (state?.phase) {
    case SignInPhase.denied:
      return (Tone.info, MacPoolIcons.info, s[S.signInDenied]);
    case SignInPhase.expired:
      return (Tone.warning, MacPoolIcons.triangleAlert, s[S.signInExpired]);
    case SignInPhase.failed:
      return (
        Tone.danger,
        MacPoolIcons.circleAlert,
        _failureText(s, state!),
      );
    case SignInPhase.starting:
    case SignInPhase.waiting:
      return null;
    case null:
      if (session.signedOutReason == SignedOutReason.tokenRejected) {
        return (Tone.warning, MacPoolIcons.triangleAlert, s[S.sessionExpired]);
      }
      return null;
  }
}

String _failureText(MacPoolStrings s, SignInState state) {
  if (state.failure != SignInFailure.startFailed) {
    return s[S.signInFailedOther];
  }
  final e = state.error;
  if (e == null) return s[S.signInFailedOther];
  if (e.isRateLimited) return s[S.signInFailedRateLimited];
  return switch (e.kind) {
    ApiFailureKind.network => s[S.signInFailedNetwork],
    ApiFailureKind.serviceUnavailable => s[S.signInFailedService],
    _ => s[S.signInFailedOther],
  };
}

/// Idle, starting, denied, expired, failed: the two actions.
class _StartBox extends StatelessWidget {
  const _StartBox({required this.session, required this.state});

  final SessionController session;
  final SignInState? state;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final starting = state?.phase == SignInPhase.starting;
    final note = _noteFor(s, session, state);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(s[S.signInTitle], textAlign: TextAlign.center, style: text.title1),
        const SizedBox(height: 4 + 16),
        if (note != null) ...[
          MpNote(tone: note.$1, icon: note.$2, child: Text(note.$3)),
          const SizedBox(height: 16),
        ],
        Text(s[S.signInIntro],
            textAlign: TextAlign.center,
            style: text.callout.copyWith(color: t.textSecondary)),
        const SizedBox(height: 16),
        MpButton(
          label: starting ? s[S.signInStarting] : s[S.signIn],
          semanticLabel:
              starting ? null : '${s[S.signIn]} (${s[S.opensInBrowser]})',
          size: ButtonSize.large,
          expand: true,
          busy: starting,
          trailingIcon: starting ? null : MacPoolIcons.arrowUpRight,
          onPressed: () => session.startSignIn(),
        ),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: [
            Text(s[S.newToMacPool],
                style: text.callout.copyWith(color: t.textSecondary)),
            MpButton(
              kind: ButtonKind.text,
              strongText: true,
              label: s[S.createAccount],
              semanticLabel:
                  '${s[S.createAccount]} (${s[S.opensInBrowser]})',
              onPressed:
                  starting ? null : () => session.startSignIn(register: true),
            ),
          ],
        ),
      ],
    );
  }
}

/// Waiting for the customer to allow the sign-in in the browser.
class _WaitingBox extends StatelessWidget {
  const _WaitingBox(
      {required this.session, required this.state, required this.now});

  final SessionController session;
  final SignInState state;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final t = context.mp;
    final text = context.mpText;
    final code = state.code ?? '';
    final shownCode = code.length == 6
        ? '${code.substring(0, 3)} ${code.substring(3)}'
        : code;
    final expiresAt = state.expiresAt;
    final checkError = state.lastCheckError;
    final url = state.pageUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: t.fill, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: MacPoolIcon(MacPoolIcons.globe,
                size: 32, color: t.textSecondary),
          ),
        ),
        const SizedBox(height: 16),
        Text(
            state.register ? s[S.registerWaitTitle] : s[S.signInWaitTitle],
            textAlign: TextAlign.center,
            style: text.title3),
        const SizedBox(height: 8),
        Text(
            state.register ? s[S.registerWaitHint] : s[S.signInWaitHint],
            textAlign: TextAlign.center,
            style: text.callout.copyWith(color: t.textSecondary)),
        const SizedBox(height: 16),
        Semantics(
          label: '${s[S.confirmationCode]} ${code.split('').join(' ')}',
          excludeSemantics: true,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: t.raise,
              borderRadius: BorderRadius.circular(MacPoolMetrics.radiusMd),
            ),
            child: Column(
              children: [
                Text(s[S.confirmationCode], style: text.caption),
                Text(
                  shownCode,
                  key: const ValueKey('macpool-sign-in-code'),
                  style: text
                      .mono(MacPoolMetrics.textCatalogue,
                          weight: MacPoolMetrics.weightSemibold)
                      .copyWith(letterSpacing: 4, height: 1.3),
                ),
                if (expiresAt != null)
                  Text(
                      s.f(S.codeValidUntil,
                          {'time': formatMoment(s, expiresAt, now())}),
                      style: text.caption),
              ],
            ),
          ),
        ),
        if (checkError != null) ...[
          const SizedBox(height: 12),
          MpNote(
            tone: Tone.warning,
            icon: MacPoolIcons.triangleAlert,
            child: Text(_checkErrorText(s, checkError)),
          ),
        ],
        if (state.openFailed && url != null) ...[
          const SizedBox(height: 12),
          _OpenFailed(url: url),
        ],
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 8,
          children: [
            MpButton(
              kind: ButtonKind.secondary,
              label: s[S.openPageAgain],
              semanticLabel: '${s[S.openPageAgain]} (${s[S.opensInBrowser]})',
              icon: MacPoolIcons.arrowUpRight,
              onPressed: () => session.openSignInPage(),
            ),
            MpButton(
              kind: ButtonKind.quiet,
              label: s[S.cancel],
              onPressed: session.cancelSignIn,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(height: 1, color: t.separator),
        const SizedBox(height: 16),
        Text(s[S.alreadyDone],
            textAlign: TextAlign.center,
            style: text.callout.copyWith(
                fontWeight: MacPoolMetrics.weightSemibold)),
        const SizedBox(height: 12),
        Center(
          child: MpButton(
            label: state.checking ? s[S.checking] : s[S.continueAction],
            size: ButtonSize.large,
            minWidth: 144,
            busy: state.checking,
            icon: state.checking ? null : MacPoolIcons.arrowRight,
            onPressed: () => session.checkNow(),
          ),
        ),
      ],
    );
  }

  static String _checkErrorText(MacPoolStrings s, MacPoolApiException e) =>
      switch (e.kind) {
        ApiFailureKind.network => s[S.checkFailedNetwork],
        ApiFailureKind.serviceUnavailable => s[S.checkFailedService],
        _ => e.isRateLimited ? s[S.checkFailedService] : s[S.checkFailedOther],
      };
}

/// The browser could not be opened: the address to copy.
class _OpenFailed extends StatefulWidget {
  const _OpenFailed({required this.url});

  final String url;

  @override
  State<_OpenFailed> createState() => _OpenFailedState();
}

class _OpenFailedState extends State<_OpenFailed> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final t = context.mp;
    return MpNote(
      tone: Tone.warning,
      icon: MacPoolIcons.triangleAlert,
      actions: [
        MpNoteAction(
          label: _copied ? s[S.copied] : s[S.copy],
          icon: _copied ? MacPoolIcons.check : MacPoolIcons.copy,
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: widget.url));
            if (mounted) setState(() => _copied = true);
          },
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s[S.openFailed]),
          const SizedBox(height: 4),
          Text(widget.url,
              style: context.mpText
                  .mono(MacPoolMetrics.textCaption, color: t.text)),
        ],
      ),
    );
  }
}
