import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../interceptors/dio_interceptor.dart';
import '../interceptors/http_interceptor.dart';
import '../interceptors/http_overrides_manager.dart';
import '../models/api_event.dart';
import '../models/console_log_entry.dart';
import '../models/mock_rule.dart';
import '../models/replay_request.dart';
import '../models/websocket_event.dart';
import '../overlay/inspector_overlay.dart';
import '../services/api_event_manager.dart';
import '../services/mock_interceptor_service.dart';
import '../services/performance_monitor.dart';
import '../services/request_replay_service.dart';
import '../services/request_storage.dart';
import '../services/websocket_tracker.dart';
import '../tracking/caller_resolver.dart';
import '../tracking/navigator_observer.dart';
import '../tracking/screen_resolver.dart';
import '../tracking/screen_tracker.dart';
import 'inspector_config.dart';
import 'inspector_controller.dart';
import 'inspector_initializer.dart';

/// Main entry point for **Flutter Auto API Inspector**.
///
/// Initialize once in `main()`, attach [navigatorObserver] to `MaterialApp`,
/// wrap your app with `builder: ApiInspector.builder`, and connect your Dio
/// or `package:http` clients (or enable `enableHttpOverrides` on mobile).
///
/// ```dart
/// void main() {
///   WidgetsFlutterBinding.ensureInitialized();
///   ApiInspector.initialize();
///   ApiInspector.runWithConsoleCapture(() => runApp(const MyApp()));
/// }
/// ```
class ApiInspector {
  ApiInspector._();

  static InspectorInitializer? _runtime;
  static ApiInspectorNavigatorObserver? _rootObserver;

  static InspectorInitializer get _ensureRuntime {
    return _runtime ??= InspectorInitializer(
      config: const ApiInspectorConfig(),
    );
  }

  /// Initializes the inspector with the supplied [config].
  /// Safe to call multiple times (updates configuration in place).
  static void initialize({
    ApiInspectorConfig config = const ApiInspectorConfig(),
    void Function(String message)? consoleOutputSink,
  }) {
    CallerResolver.registerHostStackTrace(StackTrace.current);
    if (_runtime == null || consoleOutputSink != null) {
      _runtime?.dispose();
      _runtime = InspectorInitializer(
        config: config,
        consoleOutputSink: consoleOutputSink,
      );
      _rootObserver = null;
    } else {
      _runtime!.updateConfig(config);
    }
  }

  /// Updates configuration dynamically at runtime.
  static void updateConfig(ApiInspectorConfig config) {
    _ensureRuntime.updateConfig(config);
  }

  /// Whether [initialize] has been called or auto-initialized.
  static bool get isInitialized => _runtime != null;

  /// Active configuration.
  static ApiInspectorConfig get config => _ensureRuntime.config;

  /// Whether capturing is enabled in configuration.
  static bool get isEnabled => _ensureRuntime.config.enabled;

  /// Whether capturing is temporarily paused by the user.
  static bool get isPaused => _ensureRuntime.eventManager.isPaused;

  /// Reactive pause state notifier.
  static ValueNotifier<bool> get isPausedNotifier =>
      _ensureRuntime.eventManager.isPausedNotifier;

  /// Internal event manager (exposed for advanced/custom adapters).
  static ApiEventManager get eventManager => _ensureRuntime.eventManager;

  /// Request Replay & Edit (Mini Postman) execution engine.
  static RequestReplayService get replayService => _ensureRuntime.replayService;

  /// In-App API Mocking & Chaos Mode rule registry.
  static MockInterceptorService get mockService => _ensureRuntime.mockService;

  /// Real-Time WebSocket / Socket.IO traffic tracker.
  static WebSocketTracker get webSocketTracker =>
      _ensureRuntime.webSocketTracker;

  /// Bounded in-memory storage (listenable for custom UI integrations).
  static RequestStorage get storage => _ensureRuntime.storage;

  /// Screen tracking engine.
  static ScreenTracker get screenTracker => _ensureRuntime.screenTracker;

  /// Dashboard & overlay UI state controller.
  static InspectorController get controller => _ensureRuntime.controller;

  /// Current active Flutter screen name.
  static String get currentScreen => _ensureRuntime.screenTracker.currentScreen;

  /// All captured API events, newest first.
  static List<ApiEvent> get events => _ensureRuntime.storage.events;

  /// All captured In-App Debug Console entries.
  static List<ConsoleLogEntry> get consoleLogs =>
      _ensureRuntime.storage.consoleLogs;

  /// All captured WebSocket / real-time frame events, newest first.
  static List<WebSocketFrameEvent> get webSocketEvents =>
      _ensureRuntime.storage.webSocketEvents;

  /// Aggregated live metrics across all stored requests.
  static InspectorMetrics get metrics => PerformanceMonitor.compute(
        events,
        slowThreshold: config.slowRequestThreshold,
      );

  /// Primary [NavigatorObserver] to add to `MaterialApp.navigatorObservers`
  /// or `GoRouter.observers`.
  static ApiInspectorNavigatorObserver get navigatorObserver {
    final runtime = _ensureRuntime;
    return _rootObserver ??= ApiInspectorNavigatorObserver(
      tracker: runtime.screenTracker,
      routeNameExtractor: runtime.config.routeNameExtractor,
      isEnabled: () =>
          runtime.config.enabled && runtime.config.enableScreenTracking,
      trackPopupRoutes: () => runtime.config.trackPopupRoutes,
      onScreenChanged: runtime.consoleLogger.logNavigation,
    );
  }

  /// Creates an additional [NavigatorObserver] for nested navigators,
  /// `StatefulShellRoute` branches, or tab-specific navigators.
  static ApiInspectorNavigatorObserver createNavigatorObserver({
    String? navigatorName,
    RouteNameExtractor? routeNameExtractor,
  }) {
    final runtime = _ensureRuntime;
    return ApiInspectorNavigatorObserver(
      tracker: runtime.screenTracker,
      routeNameExtractor:
          routeNameExtractor ?? runtime.config.routeNameExtractor,
      isEnabled: () =>
          runtime.config.enabled && runtime.config.enableScreenTracking,
      trackPopupRoutes: () => runtime.config.trackPopupRoutes,
      navigatorName: navigatorName,
      onScreenChanged: runtime.consoleLogger.logNavigation,
    );
  }

  /// Manually updates the active screen name. Useful for bottom navigation tabs
  /// (`IndexedStack`, `TabBarView`) that do not push a new Flutter [Route].
  static void setCurrentScreen(String screenName, {String? routePath}) {
    if (!config.enabled || !config.enableScreenTracking) return;
    _ensureRuntime.screenTracker.setCurrentScreen(
      screenName,
      routePath: routePath,
    );
    _ensureRuntime.consoleLogger.logNavigation(screenName, routePath);
  }

  /// Priority 1 per-request screen override helper working across **Dio**,
  /// **`package:http`**, and **`dart:io`** calls (including async/await).
  ///
  /// Ideal when prefetching another screen's data (e.g. loading Profile data
  /// from HomeScreen) so the Inspector groups it under `ProfileScreen` with a
  /// `Prefetched from HomeScreen` badge:
  ///
  /// ```dart
  /// await ApiInspector.withScreen(
  ///   'ProfileScreen',
  ///   () => dio.get('/api/profile'),
  /// );
  /// ```
  static R withScreen<R>(String screenName, R Function() body) {
    return ScreenResolver.runWithScreen<R>(screenName, body);
  }

  /// Returns a Dio `extra` map tagging a single request with its owning
  /// [screenName] (Priority 1 override).
  ///
  /// ```dart
  /// dio.get('/api/profile', options: Options(extra: ApiInspector.screenExtra('ProfileScreen')));
  /// ```
  static Map<String, dynamic> screenExtra(String screenName) {
    return <String, dynamic>{config.screenExtraKey: screenName};
  }

  /// Convenience helper returning Dio [Options] pre-tagged with [screenName]
  /// (Priority 1 override).
  static Options screenOptions(String screenName, {Options? base}) {
    final mergedExtra = <String, dynamic>{
      if (base?.extra != null) ...base!.extra!,
      config.screenExtraKey: screenName,
    };
    return (base ?? Options()).copyWith(extra: mergedExtra);
  }

  /// Tags all HTTP requests started inside [body] (across Dio, `package:http`,
  /// and `dart:io`, including `async`/`await`) with an explicit [callerLabel]
  /// such as `'CheckoutController.submitOrder'`.
  static R withCaller<R>(String callerLabel, R Function() body) {
    return CallerResolver.runWithCaller<R>(callerLabel, body);
  }

  /// Captures the synchronous caller stack (Controller + UI Widget) before an
  /// async gap (such as connectivity or token-refresh `await`s in a custom
  /// `ApiProvider`) and preserves it across `await` boundaries on all platforms
  /// including Flutter Web.
  static R preserveCaller<R>(R Function() body) {
    return CallerResolver.preserveCallerStack<R>(body);
  }

  /// Convenience helper returning Dio [Options] pre-tagged with [callerLabel].
  static Options callerOptions(String callerLabel, {Options? base}) {
    final mergedExtra = <String, dynamic>{
      if (base?.extra != null) ...base!.extra!,
      config.callerExtraKey: callerLabel,
    };
    return (base ?? Options()).copyWith(extra: mergedExtra);
  }

  /// Mode A — Attaches the API Inspector interceptor to an existing [Dio]
  /// instance (idempotent: avoids attaching duplicate interceptors).
  static Dio attachDio(Dio dio) {
    final alreadyAttached = dio.interceptors
        .any((interceptor) => interceptor is ApiInspectorDioInterceptor);
    if (!alreadyAttached) {
      dio.interceptors.add(
        ApiInspectorDioInterceptor(_ensureRuntime.eventManager, dio: dio),
      );
    }
    return dio;
  }

  /// Mode C — Creates a package-managed [Dio] instance pre-configured with
  /// [ApiInspectorDioInterceptor].
  static Dio createDio([BaseOptions? options]) {
    final dio = Dio(options);
    return attachDio(dio);
  }

  /// Returns a [Dio] interceptor instance for manual registration.
  static ApiInspectorDioInterceptor get dioInterceptor =>
      ApiInspectorDioInterceptor(_ensureRuntime.eventManager);

  /// Mode B — Wraps a `package:http` [http.Client] with automatic inspection.
  static http.Client attachHttp([http.Client? client]) {
    if (client is ApiInspectorHttpClient) return client;
    return ApiInspectorHttpClient(_ensureRuntime.eventManager, inner: client);
  }

  /// Convenience helper that creates a new monitored `package:http` client.
  static http.Client createHttpClient() => attachHttp();

  /// Installs optional global `dart:io` `HttpOverrides` on mobile/desktop.
  /// Safe no-op on Flutter Web.
  static void installHttpOverrides() {
    if (!config.enabled) return;
    HttpOverridesManager.install(_ensureRuntime.eventManager);
  }

  /// Removes the global `dart:io` `HttpOverrides` wrapper.
  static void uninstallHttpOverrides() {
    HttpOverridesManager.uninstall();
  }

  /// Runs [body] inside a Zone that mirrors standard `print(...)` calls into
  /// the In-App Debug Console while keeping IDE Debug Console output intact.
  static R runWithConsoleCapture<R>(R Function() body) {
    return _ensureRuntime.consoleLogger.runWithPrintCapture(body);
  }

  /// Writes a custom log line to both the IDE Debug Console and In-App Console.
  static void log(
    String message, {
    ConsoleLogLevel level = ConsoleLogLevel.info,
    String tag = 'APP',
    String? screenName,
    String? stackTrace,
  }) {
    _ensureRuntime.consoleLogger.addCustomLog(
      message,
      level: level,
      tag: tag,
      screenName: screenName,
      stackTrace: stackTrace,
    );
  }

  /// Convenient `MaterialApp.builder` callback that injects [ApiInspectorOverlay]
  /// safely inside `MaterialApp` so Theme, Directionality, and Overlay work
  /// reliably on Android, iOS, and Web.
  ///
  /// ```dart
  /// MaterialApp(
  ///   builder: ApiInspector.builder,
  ///   navigatorObservers: [ApiInspector.navigatorObserver],
  ///   home: const HomeScreen(),
  /// );
  /// ```
  static Widget builder(BuildContext context, Widget? child) {
    return ApiInspectorOverlay(
      child: child ?? const SizedBox.shrink(),
    );
  }

  /// Programmatically opens the In-App Inspector Dashboard.
  static void openDashboard({InspectorTab? tab}) {
    if (!config.enabled || !config.enableDashboard) return;
    _ensureRuntime.controller.open(tab: tab);
  }

  /// Programmatically closes the In-App Inspector Dashboard.
  static void closeDashboard() => _ensureRuntime.controller.close();

  /// Toggles the In-App Inspector Dashboard visibility.
  static void toggleDashboard() {
    if (!config.enabled || !config.enableDashboard) return;
    _ensureRuntime.controller.toggle();
  }

  /// Pauses capturing new network requests while retaining existing history.
  static void pause() => _ensureRuntime.eventManager.pause();

  /// Resumes capturing network requests.
  static void resume() => _ensureRuntime.eventManager.resume();

  /// Replays a previously captured [ApiEvent] (1-tap) or dispatches an edited
  /// [overrideSpec] directly from inside the app.
  static Future<ReplayResult> replayEvent(
    ApiEvent event, {
    ReplayRequestSpec? overrideSpec,
  }) {
    return _ensureRuntime.replayService.replay(
      event,
      overrideSpec: overrideSpec,
    );
  }

  /// Clears stored API request history.
  static void clearHistory() {
    _ensureRuntime.replayService.clear();
    _ensureRuntime.storage.clearEvents();
  }

  /// Clears stored In-App Debug Console logs.
  static void clearConsoleLogs() => _ensureRuntime.storage.clearConsoleLogs();

  /// Clears both API request history and In-App Debug Console logs.
  static void clearAll() {
    _ensureRuntime.replayService.clear();
    _ensureRuntime.storage.clearAll();
  }

  /// Adds or updates an In-App API Mock / Chaos Testing rule.
  static void addMockRule(MockRule rule) =>
      _ensureRuntime.mockService.addRule(rule);

  /// Toggles an existing Mock / Chaos rule ON or OFF.
  static void toggleMockRule(String ruleId) =>
      _ensureRuntime.mockService.toggleRule(ruleId);

  /// Removes a Mock / Chaos rule by [ruleId].
  static void removeMockRule(String ruleId) =>
      _ensureRuntime.mockService.removeRule(ruleId);

  /// Disables all active Mock / Chaos rules without deleting them.
  static void disableAllMockRules() => _ensureRuntime.mockService.disableAll();

  /// Removes all Mock / Chaos rules.
  static void clearMockRules() => _ensureRuntime.mockService.clear();

  /// Opens a tracked WebSocket / Socket.IO session handle for effortless
  /// `send()`, `receive()`, `error()`, `close()`, and `wrapStream()` capture.
  static ApiInspectorWebSocketSession openWebSocketSession(
    String url, {
    String? connectionId,
    Map<String, dynamic>? headers,
  }) =>
      _ensureRuntime.webSocketTracker.openSession(
        url,
        connectionId: connectionId,
        headers: headers,
      );

  /// Records a new WebSocket connection and returns its `connectionId`.
  static String trackWebSocketConnect(
    String url, {
    String? connectionId,
    Map<String, dynamic>? headers,
  }) =>
      _ensureRuntime.webSocketTracker.recordConnect(
        url,
        connectionId: connectionId,
        headers: headers,
      );

  /// Records an outgoing WebSocket / Socket.IO message frame.
  static void trackWebSocketSend(
    String connectionId,
    dynamic payload, {
    String? url,
    String? eventName,
  }) =>
      _ensureRuntime.webSocketTracker.recordSend(
        connectionId,
        payload,
        url: url,
        eventName: eventName,
      );

  /// Records an incoming WebSocket / Socket.IO message frame.
  static void trackWebSocketReceive(
    String connectionId,
    dynamic payload, {
    String? url,
    String? eventName,
  }) =>
      _ensureRuntime.webSocketTracker.recordReceive(
        connectionId,
        payload,
        url: url,
        eventName: eventName,
      );

  /// Records a WebSocket transport error.
  static void trackWebSocketError(
    String connectionId,
    Object error, {
    String? url,
  }) =>
      _ensureRuntime.webSocketTracker.recordError(
        connectionId,
        error,
        url: url,
      );

  /// Records a WebSocket close event.
  static void trackWebSocketClose(
    String connectionId, {
    int? code,
    String? reason,
    String? url,
  }) =>
      _ensureRuntime.webSocketTracker.recordClose(
        connectionId,
        code: code,
        reason: reason,
        url: url,
      );

  /// Clears stored WebSocket / real-time frame history.
  static void clearWebSocketEvents() {
    _ensureRuntime.webSocketTracker.clear();
    _ensureRuntime.storage.clearWebSocketEvents();
  }

  /// Generates a ready-to-paste, sensitive-data-masked QA Bug Report
  /// (Slack / Jira / GitHub / WhatsApp Markdown) for [event].
  static String generateBugReport(ApiEvent event) =>
      _ensureRuntime.eventManager.generateBugReport(event);

  /// Exports captured history as a standard **HAR 1.2** JSON string
  /// (importable in Chrome DevTools, Postman, and Charles Proxy).
  static String exportHistoryAsHar({List<ApiEvent>? events}) =>
      _ensureRuntime.eventManager.exportHistoryAsHar(events: events);

  /// Exports captured history as a pretty-printed, sensitive-data-masked JSON string.
  static String exportHistoryAsJson({bool includeConsoleLogs = false}) {
    return _ensureRuntime.eventManager.exportHistoryAsJson(
      includeConsoleLogs: includeConsoleLogs,
    );
  }

  /// Disposes hooks and resets state (primarily intended for automated tests).
  static void dispose() {
    CallerResolver.resetDetectedHostPackage();
    _runtime?.dispose();
    _runtime = null;
    _rootObserver = null;
  }
}
