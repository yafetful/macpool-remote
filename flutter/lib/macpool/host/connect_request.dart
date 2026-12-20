// What a click on "Connect" turns into. No RustDesk imports; the host
// passes the result to RustDesk's session start (rustdesk_bridge.dart).

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/macpool/api/api.dart';

/// A remote session to open: the machine's remote ID and its permanent
/// password from the account. The password is handed to RustDesk as an
/// address-book "shared" password, which RustDesk uses for this one login
/// and never writes to its peer store (see client/INTEGRATION.md, item 2).
@immutable
class MacPoolConnectRequest {
  const MacPoolConnectRequest({required this.peerId, required this.password});

  final String peerId;
  final String password;

  @override
  String toString() => 'MacPoolConnectRequest($peerId, password: <redacted>)';
}

/// The session for [order], or null when MacPool Remote must not connect:
/// the order's view does not say "can connect" (acceleration off, traffic
/// used up, on hold, reconfiguring, moving, ...) or there are no usable
/// connection details. The UI only offers "Connect" when the view allows
/// it; this is the host's own check before anything is started.
MacPoolConnectRequest? connectRequestFor(Order order) {
  if (!machineViewOf(order).canConnect) return null;
  final access = order.usableAccess;
  if (access == null || !access.canConnectWithRemote) return null;
  // RustDesk IDs are shown grouped with spaces; the ID itself has none.
  final id = access.rustdeskId!.replaceAll(RegExp(r'\s'), '');
  if (id.isEmpty) return null;
  return MacPoolConnectRequest(peerId: id, password: access.remotePassword!);
}
