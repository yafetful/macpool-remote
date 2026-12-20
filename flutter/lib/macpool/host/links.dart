// The app's own links (`macpoolremote://...`). No RustDesk imports: the
// rebrand calls [MacPoolLinks.intercept] from RustDesk's handleUriLink()
// in flutter/lib/common.dart, which every link path on desktop goes
// through (start-up arguments, the uni_links stream, the macOS "_url" IPC).

import 'app_info.dart';

/// A link with this app's scheme.
enum MacPoolLink {
  /// `macpoolremote://signed-in`: the portal's sign-in confirmation page
  /// opens it after "Allow". It only brings the window to the front; the
  /// sign-in itself is picked up by polling.
  signedIn,

  /// `macpoolremote://paid`: the portal's page after a payment. It only
  /// brings the window to the front; payments are checked by polling.
  paid,

  /// Any other link with this scheme. MacPool Remote connects only through
  /// the machine list, so RustDesk's own link actions (connect to an ID,
  /// with a password in the query, file transfer, port forward, ...) are
  /// not available: a web page must not be able to start a session to a
  /// machine of its choosing. The window is brought to the front.
  other,
}

/// Classifies a link given the way RustDesk's handleUriLink() receives it:
/// the process arguments (only the first one can be a link), a parsed
/// [uri] or a [uriString]. Null when it is not a link of [scheme]; then
/// RustDesk handles it as before (e.g. `--connect <id>` arguments).
///
/// Parameters, a fragment and a trailing slash are ignored: browsers add a
/// slash, and the portal sends none of the others.
MacPoolLink? macPoolLinkOf({
  List<String>? cmdArgs,
  Uri? uri,
  String? uriString,
  String scheme = kMacPoolUriScheme,
}) {
  if (cmdArgs != null && cmdArgs.isNotEmpty) {
    return _ofString(cmdArgs.first, scheme);
  }
  if (uri != null) return _ofUri(uri, scheme);
  if (uriString != null) return _ofString(uriString, scheme);
  return null;
}

MacPoolLink? _ofString(String text, String scheme) {
  var s = text.trim();
  if (s.length >= 2 && s.startsWith('"') && s.endsWith('"')) {
    s = s.substring(1, s.length - 1).trim();
  }
  if (!s.toLowerCase().startsWith('${scheme.toLowerCase()}:')) return null;
  final uri = Uri.tryParse(s);
  // Ours, but unreadable: still never handed to RustDesk.
  if (uri == null) return MacPoolLink.other;
  return _ofUri(uri, scheme) ?? MacPoolLink.other;
}

MacPoolLink? _ofUri(Uri uri, String scheme) {
  if (uri.scheme.toLowerCase() != scheme.toLowerCase()) return null;
  final path = uri.path;
  if (path.isNotEmpty && path != '/') return MacPoolLink.other;
  return switch (uri.host.toLowerCase()) {
    'signed-in' => MacPoolLink.signedIn,
    'paid' => MacPoolLink.paid,
    _ => MacPoolLink.other,
  };
}

/// Where RustDesk hands this app's links over.
abstract final class MacPoolLinks {
  /// Set by the host while the MacPool home is mounted. Called with every
  /// link of this app's scheme; it brings the window to the front and
  /// re-checks what the link is about. Null: the link is dropped (at a
  /// cold start nothing is pending anyway).
  static void Function(MacPoolLink link)? handler;

  /// Called first in RustDesk's handleUriLink(). Returns true when the link
  /// has this app's scheme: it has been passed to [handler], and RustDesk
  /// must not act on it. The rebrand then returns false from
  /// handleUriLink(), so that at start-up the main window is shown (true
  /// would keep it hidden for a session window) and the macOS IPC path
  /// brings it to the front.
  static bool intercept({List<String>? cmdArgs, Uri? uri, String? uriString}) {
    final link = macPoolLinkOf(cmdArgs: cmdArgs, uri: uri, uriString: uriString);
    if (link == null) return false;
    handler?.call(link);
    return true;
  }
}
