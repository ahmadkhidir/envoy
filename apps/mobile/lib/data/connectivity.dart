// Connectivity probe for offline states (C-001..C-016 offline rows in
// screens 01/04). No connectivity package is in this phase's owned
// manifest, so the default probe resolves the Core Service host over
// DNS; callers also learn about lost connectivity from the API client
// mapping SocketException to EnvoyOfflineException.

import 'dart:io';

abstract class ConnectivityChecker {
  Future<bool> isOnline();
}

/// Default probe: DNS resolution of the configured Core Service host.
/// No timer race here: a widget-tree probe must not strand a pending
/// timer, and the OS resolver bounds the failure on its own. Callers
/// also learn about lost connectivity from failed requests.
class HostConnectivityChecker implements ConnectivityChecker {
  const HostConnectivityChecker(this.host);

  final String host;

  @override
  Future<bool> isOnline() async {
    try {
      final results = await InternetAddress.lookup(host);
      return results.isNotEmpty;
    } catch (_) {
      return false;
    }
  }
}
