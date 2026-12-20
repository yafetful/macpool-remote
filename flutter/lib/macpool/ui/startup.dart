import 'package:flutter/widgets.dart';

import 'art.dart';
import 'icons.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

// Start-up (design A1): the splash while the stored session is read, and the
// blocking "update required" screen.

/// Centres [child] in the window (`.centerpage`).
class CenterPage extends StatelessWidget {
  const CenterPage({super.key, required this.child, this.topInset = 0});

  final Widget child;
  final double topInset;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: c.maxHeight),
            child: Padding(
              padding: EdgeInsets.fromLTRB(24, 24 + topInset, 24, 24),
              child: Center(child: child),
            ),
          ),
        ),
      );
}

/// The logo and "starting" while [SessionController.start] runs.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, this.topInset = 0});

  final double topInset;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    return CenterPage(
      topInset: topInset,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MacPoolLogo(width: 240),
          const SizedBox(height: 24),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MpSpinner(size: 16, color: t.textSecondary),
              const SizedBox(width: 8),
              Text(context.s[S.starting], style: context.mpText.footnote),
            ],
          ),
        ],
      ),
    );
  }
}

/// Blocks the app: this version is below the minimum. Only the download
/// link works.
class UpdateRequiredScreen extends StatelessWidget {
  const UpdateRequiredScreen({
    super.key,
    required this.currentVersion,
    required this.latestVersion,
    required this.downloadUrl,
    required this.onOpenDownload,
    this.topInset = 0,
  });

  final String currentVersion;
  final String? latestVersion;
  final String? downloadUrl;
  final ValueChanged<String> onOpenDownload;
  final double topInset;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final text = context.mpText;
    final url = downloadUrl;
    final latest = latestVersion;
    return CenterPage(
      topInset: topInset,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MacPoolMark(size: 56),
            const SizedBox(height: 8 + 16),
            Text(s[S.updateRequiredTitle],
                textAlign: TextAlign.center, style: text.title1),
            const SizedBox(height: 16),
            Text(
              latest == null
                  ? s.f(S.versionCurrent, {'current': currentVersion})
                  : s.f(S.versionCurrentLatest,
                      {'current': currentVersion, 'latest': latest}),
              textAlign: TextAlign.center,
              style: text.footnote,
            ),
            const SizedBox(height: 16),
            mpParagraph(context, s[S.updateRequiredBody],
                textAlign: TextAlign.center,
                style: text.callout.copyWith(color: context.mp.textSecondary)),
            const SizedBox(height: 16),
            MpButton(
              label: s[S.downloadNewVersion],
              semanticLabel:
                  '${s[S.downloadNewVersion]} (${s[S.opensInBrowser]})',
              size: ButtonSize.large,
              trailingIcon: MacPoolIcons.arrowUpRight,
              onPressed: url == null ? null : () => onOpenDownload(url),
            ),
          ],
        ),
      ),
    );
  }
}
