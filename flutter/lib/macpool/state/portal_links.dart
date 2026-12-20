// Opening portal pages from the client: the portal's client API document,
// section 6.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/macpool/api/api.dart';

import 'session_controller.dart';

enum PortalOpenOutcome {
  /// The page was opened in the system browser (signed in, or directly for
  /// a page that needs no sign-in).
  opened,

  /// The browser could not be opened. [PortalOpenResult.pageUrl] is the
  /// page's plain address to show for copying (the one-time link is not
  /// kept: it signs the browser in).
  browserFailed,

  /// No link: the portal could not be reached (network, or 502/503/504
  /// without a code).
  offline,

  /// No link: the portal refused (see [PortalOpenResult.error], e.g. 429
  /// `too_many_requests`), or its answer could not be read.
  rejected,

  /// Not signed in, or 401 `not_signed_in` (the session has been signed
  /// out).
  signedOut,

  /// Another link is being requested; nothing was sent.
  busy,
}

/// What [PortalLinks.open] ended with.
@immutable
class PortalOpenResult {
  const PortalOpenResult(
    this.outcome, {
    required this.path,
    this.error,
    this.fallbackAvailable = false,
    this.pageUrl,
  });

  final PortalOpenOutcome outcome;

  /// The page asked for.
  final String path;

  final MacPoolApiException? error;

  /// No signed-in link could be obtained, but the page can still be opened
  /// without one ([PortalLinks.openWithoutSignIn]): the browser lands on
  /// the page signed out and the portal asks the customer to sign in
  /// (document section 6, item 2). Offer it as a choice, not silently.
  final bool fallbackAvailable;

  /// The page's plain address (no sign-in code), for
  /// [PortalOpenOutcome.browserFailed] and the fallback.
  final String? pageUrl;

  @override
  String toString() => 'PortalOpenResult(${outcome.name}'
      '${error == null ? '' : ', ${error!.kind.name}'}'
      '${fallbackAvailable ? ', fallback' : ''})';
}

/// Opens portal pages in the system browser, signed in through a one-time
/// link (`POST /api/client/web-link`).
///
/// The link works once, for 60 seconds: it is requested on every click and
/// never ahead of time, never cached and never stored in a field, a result
/// or a log. Pages that need no sign-in ([WebPaths.isPublicPage]) are
/// opened directly without a request.
class PortalLinks extends ChangeNotifier {
  PortalLinks({
    required this.api,
    required this.session,
    required this.openUrl,
  });

  final MacPoolApi api;
  final SessionController session;
  final UrlOpener openUrl;

  bool _disposed = false;

  String? _pendingPath;

  /// The page whose link is being requested (e.g. for a spinner); null
  /// when none.
  String? get pendingPath => _pendingPath;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// The plain address of [path] on the portal, without sign-in.
  String pageUrl(String path) => publicPageUrl(api.baseUrl, path);

  /// Opens [path] (one of [WebPaths]) on a click: requests a one-time link
  /// and opens it, or opens a page that needs no sign-in directly. Throws
  /// [ArgumentError] for a path the portal would refuse.
  Future<PortalOpenResult> open(String path) async {
    if (WebPaths.isPublicPage(path)) return _openPlain(path);
    if (!WebPaths.isValidWebLinkPath(path)) {
      throw ArgumentError.value(path, 'path', 'not a portal page path');
    }
    if (_disposed || !session.isSignedIn) {
      return PortalOpenResult(PortalOpenOutcome.signedOut, path: path);
    }
    if (_pendingPath != null) {
      return PortalOpenResult(PortalOpenOutcome.busy, path: path);
    }
    final gen = session.generation;
    _pendingPath = path;
    _notify();
    final Uri? link;
    try {
      final webLink = await api.createWebLink(path);
      link = Uri.tryParse(webLink.url);
    } on MacPoolApiException catch (e) {
      _pendingPath = null;
      _notify();
      return _failed(path, e, gen);
    } on StateError {
      _pendingPath = null;
      _notify();
      return PortalOpenResult(PortalOpenOutcome.signedOut, path: path);
    }
    _pendingPath = null;
    _notify();
    if (link == null) {
      return PortalOpenResult(PortalOpenOutcome.rejected,
          path: path, fallbackAvailable: true, pageUrl: pageUrl(path));
    }
    final ok = await _launch(link);
    return ok
        ? PortalOpenResult(PortalOpenOutcome.opened, path: path)
        : PortalOpenResult(PortalOpenOutcome.browserFailed,
            path: path, fallbackAvailable: true, pageUrl: pageUrl(path));
  }

  /// The fallback when no link could be obtained: opens the page's plain
  /// address; the portal asks the customer to sign in in the browser.
  Future<PortalOpenResult> openWithoutSignIn(String path) {
    if (!WebPaths.isPublicPage(path) && !WebPaths.isValidWebLinkPath(path)) {
      throw ArgumentError.value(path, 'path', 'not a portal page path');
    }
    return _openPlain(path);
  }

  Future<PortalOpenResult> _openPlain(String path) async {
    final url = pageUrl(path);
    final ok = await _launch(Uri.parse(url));
    return ok
        ? PortalOpenResult(PortalOpenOutcome.opened, path: path)
        : PortalOpenResult(PortalOpenOutcome.browserFailed,
            path: path, pageUrl: url);
  }

  Future<bool> _launch(Uri uri) async {
    try {
      return await openUrl(uri);
    } catch (_) {
      return false;
    }
  }

  Future<PortalOpenResult> _failed(
      String path, MacPoolApiException e, int gen) async {
    switch (e.kind) {
      case ApiFailureKind.signedOut:
        await session.handleSignedOut(generation: gen);
        return PortalOpenResult(PortalOpenOutcome.signedOut,
            path: path, error: e);
      case ApiFailureKind.network:
      case ApiFailureKind.serviceUnavailable:
        return PortalOpenResult(PortalOpenOutcome.offline,
            path: path,
            error: e,
            fallbackAvailable: true,
            pageUrl: pageUrl(path));
      case ApiFailureKind.rejected:
      case ApiFailureKind.unexpected:
        // `invalid_path`: the page itself is wrong; opening it without
        // sign-in would not help.
        final fallback = e.code != ApiErrorCode.invalidPath;
        return PortalOpenResult(PortalOpenOutcome.rejected,
            path: path,
            error: e,
            fallbackAvailable: fallback,
            pageUrl: fallback ? pageUrl(path) : null);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  String toString() => 'PortalLinks(pending: ${_pendingPath != null})';
}
