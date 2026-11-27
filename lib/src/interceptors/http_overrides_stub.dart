import '../services/api_event_manager.dart';

/// Web-safe no-op stub for `dart:io` [HttpOverrides].
void installPlatformHttpOverrides(ApiEventManager eventManager) {
  // Browser platforms use XMLHttpRequest/Fetch via Dio or package:http adapters.
}

/// Web-safe no-op stub for restoring [HttpOverrides].
void uninstallPlatformHttpOverrides() {}

/// Always false on Flutter Web where `dart:io` `HttpOverrides` is unavailable.
bool get isPlatformHttpOverridesInstalled => false;
