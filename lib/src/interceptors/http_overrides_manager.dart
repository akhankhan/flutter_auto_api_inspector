import '../services/api_event_manager.dart';
import 'http_overrides_stub.dart' if (dart.library.io) 'http_overrides_io.dart'
    as platform_overrides;

/// Cross-platform entry point for optional `dart:io` [HttpOverrides] support.
class HttpOverridesManager {
  const HttpOverridesManager._();

  static void install(ApiEventManager eventManager) {
    platform_overrides.installPlatformHttpOverrides(eventManager);
  }

  static void uninstall() {
    platform_overrides.uninstallPlatformHttpOverrides();
  }

  static bool get isInstalled =>
      platform_overrides.isPlatformHttpOverridesInstalled;
}
