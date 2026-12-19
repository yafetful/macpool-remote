// Version requirements and download links: the portal's client API
// document, section 2.

import 'json.dart';
import 'version.dart';

/// `GET /api/client/config`: version requirements and download links.
class ClientConfig {
  const ClientConfig({
    required this.minimumVersion,
    required this.latestVersion,
    required this.downloadUrl,
    required this.toolDownloads,
  });

  /// Raw strings as sent. Nullable: no requirement.
  final String? minimumVersion;
  final String? latestVersion;

  /// Where to download MacPool Remote.
  final String downloadUrl;

  /// Download links for "connect with other tools", keyed by tool. More keys
  /// may appear later; see [uuDownloadUrl] and [rustdeskDownloadUrl].
  final Map<String, String> toolDownloads;

  String? get uuDownloadUrl => toolDownloads['uu'];
  String? get rustdeskDownloadUrl => toolDownloads['rustdesk'];

  factory ClientConfig.fromJson(Object? value) {
    final json = asJsonMap(value, 'config');
    final tools = <String, String>{};
    final rawTools = optMap(json, 'tool_downloads') ?? const {};
    rawTools.forEach((k, v) {
      // Non-string values are skipped rather than rejected: this map is
      // documented to grow, and one odd entry should not hide the others.
      if (v is String) tools[k] = v;
    });
    return ClientConfig(
      minimumVersion: optString(json, 'minimum_version'),
      latestVersion: optString(json, 'latest_version'),
      downloadUrl: reqString(json, 'download_url'),
      toolDownloads: Map.unmodifiable(tools),
    );
  }

  @override
  String toString() =>
      'ClientConfig(minimum: $minimumVersion, latest: $latestVersion)';
}

enum UpdateRequirement {
  /// Nothing to show.
  none,

  /// A newer version exists: suggest updating.
  updateAvailable,

  /// Below the minimum version: show only "please update" and open the
  /// download link.
  updateRequired,
}

/// Compares the running version with [config].
///
/// [config] is the last one read successfully, or null if it was never read:
/// then there is no requirement. A server version that is
/// not three numeric parts is ignored, so a malformed value never locks the
/// customer out. An unparsable [currentVersion] also yields [none].
UpdateRequirement checkUpdate(String currentVersion, ClientConfig? config) {
  if (config == null) return UpdateRequirement.none;
  final current = AppVersion.tryParse(currentVersion);
  if (current == null) return UpdateRequirement.none;
  final minimum = AppVersion.tryParse(config.minimumVersion);
  if (minimum != null && current < minimum) {
    return UpdateRequirement.updateRequired;
  }
  final latest = AppVersion.tryParse(config.latestVersion);
  if (latest != null && current < latest) {
    return UpdateRequirement.updateAvailable;
  }
  return UpdateRequirement.none;
}
