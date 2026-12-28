import '../interceptors/http_overrides_manager.dart';
import '../logger/console_logger.dart';
import '../models/console_log_entry.dart';
import '../services/api_event_manager.dart';
import '../services/mock_interceptor_service.dart';
import '../services/request_replay_service.dart';
import '../services/request_storage.dart';
import '../services/websocket_tracker.dart';
import '../tracking/screen_tracker.dart';
import 'inspector_config.dart';
import 'inspector_controller.dart';

/// Wires together all internal components of [ApiInspector] and manages
/// lifecycle hooks (console capture and optional `dart:io` `HttpOverrides`).
class InspectorInitializer {
  InspectorInitializer({
    required ApiInspectorConfig config,
    void Function(String message)? consoleOutputSink,
  }) : _config = config {
    screenTracker = ScreenTracker(defaultScreenName: config.defaultScreenName);
    storage = RequestStorage(
      maxRequests: config.maxRequests,
      maxConsoleLogs: config.maxConsoleLogs,
      maxWebSocketEvents: config.maxWebSocketEvents,
    );
    consoleLogger = ConsoleLogger(
      storage: storage,
      screenTracker: screenTracker,
      getConfig: () => _config,
      outputSink: consoleOutputSink,
    );
    mockService = MockInterceptorService(
      isEnabled: () => _config.enabled && _config.enableMocking,
      initialRules: config.initialMockRules,
    );
    eventManager = ApiEventManager(
      config: config,
      screenTracker: screenTracker,
      storage: storage,
      consoleLogger: consoleLogger,
      mockService: mockService,
    );
    replayService = RequestReplayService(eventManager: eventManager);
    eventManager.onReplaySnapshotCaptured = replayService.storeSnapshot;
    webSocketTracker = WebSocketTracker(
      getConfig: () => _config,
      isPaused: () => eventManager.isPaused,
      screenTracker: screenTracker,
      storage: storage,
      logConsole: (
        msg, {
        level = ConsoleLogLevel.info,
        tag = 'WS',
        screenName,
      }) =>
          consoleLogger.addCustomLog(
        msg,
        level: level,
        tag: tag,
        screenName: screenName,
      ),
    );
    controller = InspectorController(darkMode: config.darkMode);

    _applyRuntimeHooks(config);
  }

  ApiInspectorConfig _config;

  late final ScreenTracker screenTracker;
  late final RequestStorage storage;
  late final ConsoleLogger consoleLogger;
  late final MockInterceptorService mockService;
  late final ApiEventManager eventManager;
  late final RequestReplayService replayService;
  late final WebSocketTracker webSocketTracker;
  late final InspectorController controller;

  ApiInspectorConfig get config => _config;

  void updateConfig(ApiInspectorConfig newConfig) {
    _config = newConfig;
    eventManager.updateConfig(newConfig);
    storage.updateLimits(
      maxRequests: newConfig.maxRequests,
      maxConsoleLogs: newConfig.maxConsoleLogs,
      maxWebSocketEvents: newConfig.maxWebSocketEvents,
    );
    controller.setDarkMode(newConfig.darkMode);
    _applyRuntimeHooks(newConfig);
  }

  void _applyRuntimeHooks(ApiInspectorConfig cfg) {
    if (cfg.enabled && cfg.captureAppConsoleLogs) {
      consoleLogger.installAppConsoleHooks();
    } else {
      consoleLogger.uninstallAppConsoleHooks();
    }

    if (cfg.enabled && cfg.enableHttpOverrides) {
      HttpOverridesManager.install(eventManager);
    } else if (HttpOverridesManager.isInstalled) {
      HttpOverridesManager.uninstall();
    }
  }

  void dispose() {
    consoleLogger.uninstallAppConsoleHooks();
    if (HttpOverridesManager.isInstalled) {
      HttpOverridesManager.uninstall();
    }
    mockService.clear();
    webSocketTracker.clear();
    replayService.clear();
    storage.clearAll();
    screenTracker.reset();
    controller.reset(darkMode: _config.darkMode);
  }
}
