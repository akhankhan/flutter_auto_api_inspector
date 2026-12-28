import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../models/mock_rule.dart';
import '../models/replay_request.dart';

/// Custom callback to derive a clean screen name from a Flutter [Route].
typedef RouteNameExtractor = String? Function(Route<dynamic> route);

/// Custom callback to determine the owning screen name for a request based on
/// its [url], HTTP [method], and the currently active [activeScreen].
typedef ScreenNameResolver = String? Function(
  String url,
  String method,
  String activeScreen,
);

/// Centralized configuration for [ApiInspector].
@immutable
class ApiInspectorConfig {
  const ApiInspectorConfig({
    this.enabled = kDebugMode,
    this.showConsoleLogs = true,
    this.captureAppConsoleLogs = true,
    this.useColoredConsoleLogs = true,
    this.showRequest = true,
    this.showResponse = true,
    this.showHeaders = false,
    this.captureHeaders = true,
    this.showRequestBody = true,
    this.showResponseBody = true,
    this.enableScreenTracking = true,
    this.enableCallerTracking = true,
    this.hostPackageName,
    this.ignoredCallerClasses = const <String>[],
    this.callerExtraKey = defaultCallerExtraKey,
    this.trackPopupRoutes = false,
    this.enableDashboard = true,
    this.showFloatingButton = true,
    this.enableHttpOverrides = false,
    this.maxRequests = 500,
    this.maxConsoleLogs = 500,
    this.maxWebSocketEvents = 500,
    this.maxBodyBytes = 256 * 1024,
    this.maxCollectionItems = 300,
    this.slowRequestThreshold = const Duration(milliseconds: 1000),
    this.enableDuplicateDetection = true,
    this.duplicateWindow = const Duration(seconds: 3),
    this.enableGraphQlDetection = true,
    this.enableMocking = true,
    this.initialMockRules = const <MockRule>[],
    this.enableRequestReplay = true,
    this.replayHandler,
    this.captureErrors = true,
    this.captureStreamBodies = false,
    this.sensitiveHeaders = defaultSensitiveHeaders,
    this.sensitiveKeys = defaultSensitiveKeys,
    this.maskPlaceholder = '***MASKED***',
    this.defaultScreenName = 'UnknownScreen',
    this.routeNameExtractor,
    this.screenRules = const <String, String>{},
    this.screenResolver,
    this.screenExtraKey = defaultScreenExtraKey,
    this.darkMode = true,
  })  : assert(maxRequests > 0, 'maxRequests must be greater than 0'),
        assert(maxConsoleLogs > 0, 'maxConsoleLogs must be greater than 0'),
        assert(maxBodyBytes > 0, 'maxBodyBytes must be greater than 0');

  /// Default Dio `RequestOptions.extra` key used for per-request screen tags.
  static const String defaultScreenExtraKey = 'inspector_screen';

  /// Default Dio `RequestOptions.extra` key used for per-request caller tags.
  static const String defaultCallerExtraKey = 'inspector_caller';

  /// Default HTTP header names automatically masked for security.
  static const List<String> defaultSensitiveHeaders = <String>[
    'authorization',
    'proxy-authorization',
    'cookie',
    'set-cookie',
    'x-api-key',
    'x-auth-token',
  ];

  /// Default JSON/query parameter keys automatically masked for security.
  static const List<String> defaultSensitiveKeys = <String>[
    'password',
    'passwd',
    'pwd',
    'secret',
    'token',
    'access_token',
    'refresh_token',
    'id_token',
    'api_key',
    'apikey',
    'credit_card',
    'card_number',
    'cvv',
    'pin',
  ];

  /// Master switch for the inspector. Defaults to `kDebugMode` so release builds
  /// remain disabled unless explicitly opted in (e.g. internal staging QA builds).
  final bool enabled;

  /// Prints structured API logs to the IDE Debug Console and In-App Console.
  final bool showConsoleLogs;

  /// Hooks `debugPrint` and `FlutterError.onError` so general app logs and
  /// Flutter framework errors also appear inside the In-App Debug Console tab.
  final bool captureAppConsoleLogs;

  /// Adds ANSI color escape codes to IDE console logs.
  final bool useColoredConsoleLogs;

  /// Includes request lines in console output.
  final bool showRequest;

  /// Includes response lines in console output.
  final bool showResponse;

  /// Includes request/response headers in IDE console output (default `false`
  /// to keep console output concise while still inspecting headers in the UI).
  final bool showHeaders;

  /// Captures request and response headers in stored events (masked).
  final bool captureHeaders;

  /// Captures and logs request bodies.
  final bool showRequestBody;

  /// Captures and logs response bodies.
  final bool showResponseBody;

  /// Enables automatic screen tracking via [ApiInspectorNavigatorObserver].
  final bool enableScreenTracking;

  /// Automatically captures the Dart call stack when a request starts to
  /// identify both the **Controller / Bloc / ViewModel** and **UI Widget**
  /// that triggered the API call (including IDE-clickable `file.dart:line` links).
  final bool enableCallerTracking;

  /// Optional Dart package name of the host application (e.g. `'my_app'`).
  /// Auto-detected automatically at `ApiInspector.initialize()` time so
  /// third-party pub plugins (`package_info_plus`, `shared_preferences`, etc.)
  /// never pollute caller badges.
  final String? hostPackageName;

  /// Optional list of shared HTTP wrapper class names (e.g. `['MyApiClient']`)
  /// to treat as service wrappers so their upstream Controller is promoted as
  /// the primary caller.
  final List<String> ignoredCallerClasses;

  /// Key inspected inside Dio `RequestOptions.extra` for per-request caller
  /// overrides (defaults to `'inspector_caller'`).
  final String callerExtraKey;

  /// Whether dialogs and bottom sheets (`PopupRoute`) update the active screen.
  /// Defaults to `false` so dropdowns/tooltips do not overwrite screen names.
  final bool trackPopupRoutes;

  /// Enables the In-App API Inspector Dashboard.
  final bool enableDashboard;

  /// Shows the draggable floating debug trigger inside [ApiInspectorOverlay].
  final bool showFloatingButton;

  /// Installs a global `dart:io` `HttpOverrides` wrapper on mobile/desktop
  /// platforms to automatically capture unattached `dart:io` / `http` calls.
  /// Ignored cleanly on Flutter Web.
  final bool enableHttpOverrides;

  /// Maximum number of recent API events retained in memory (FIFO eviction).
  final int maxRequests;

  /// Maximum number of log entries retained in the In-App Debug Console.
  final int maxConsoleLogs;

  /// Maximum number of WebSocket / real-time frame events retained in memory.
  final int maxWebSocketEvents;

  /// Maximum captured body size in bytes (default 256 KB). Payloads above this
  /// limit are safely truncated without failing or slowing down the request.
  final int maxBodyBytes;

  /// Maximum items retained per JSON array/map when sanitizing huge payloads
  /// (prevents UI jank on endpoints returning thousands of records).
  final int maxCollectionItems;

  /// Requests whose total duration meets or exceeds this threshold are tagged
  /// as slow requests.
  final Duration slowRequestThreshold;

  /// Automatically detects identical API requests (same method, normalized
  /// URL/query params, and body) fired repeatedly within [duplicateWindow] and
  /// tags them with a `2x Duplicate` / `3x Duplicate` warning badge.
  final bool enableDuplicateDetection;

  /// Sliding time window used to detect accidental duplicate / redundant API
  /// calls (defaults to `3 seconds`).
  final Duration duplicateWindow;

  /// Automatically detects GraphQL requests (`query`, `mutation`,
  /// `subscription`, batched operations, and GraphQL-level response errors)
  /// and displays `query GetOrders` / `mutation UpdateProfile` instead of
  /// generic `POST /graphql` paths.
  final bool enableGraphQlDetection;

  /// Enables In-App **API Mocking & Chaos Mode** (`401` / `500` / `Offline` /
  /// `Delay` / `Custom JSON`). Always OFF when [enabled] is false.
  final bool enableMocking;

  /// Optional initial mock / chaos rules pre-loaded at initialization time.
  final List<MockRule> initialMockRules;

  /// Enables 1-tap **Replay** and **Edit & Replay** (Mini Postman) inside the
  /// In-App Inspector Dashboard. Disabled automatically when [enabled] is false.
  final bool enableRequestReplay;

  /// Optional custom replay executor callback. When `null`, the inspector
  /// replays automatically via the original attached `Dio`/`http.Client` (or a
  /// built-in fallback `Dio` client).
  final CustomReplayHandler? replayHandler;

  /// Captures failed requests and network exceptions.
  final bool captureErrors;

  /// Whether streamed/binary download responses capture full body bytes.
  /// Defaults to `false` (metadata-only capture for large streams).
  final bool captureStreamBodies;

  /// Case-insensitive HTTP header names to mask before storage/logging/export.
  final List<String> sensitiveHeaders;

  /// Case-insensitive JSON and query parameter keys to mask recursively.
  final List<String> sensitiveKeys;

  /// Replacement text for masked sensitive values.
  final String maskPlaceholder;

  /// Fallback screen label when no route has been observed yet.
  final String defaultScreenName;

  /// Optional callback to customize screen names from Flutter [Route]s
  /// (useful for `GoRouter`, `AutoRoute`, or custom page builders).
  final RouteNameExtractor? routeNameExtractor;

  /// URL-to-Screen mapping rules for automatically grouping prefetched or
  /// background API calls under their owning screen.
  ///
  /// Supports path/URL substrings (e.g. `'/api/profile': 'ProfileScreen'`),
  /// simple `*` wildcards (e.g. `'/api/orders/*/items': 'OrderDetailScreen'`),
  /// or regular expressions prefixed with `regex:` (e.g. `'regex:^/api/v\\d+/cart'`).
  /// When multiple rules match, the most specific (longest) pattern wins.
  final Map<String, String> screenRules;

  /// Optional programmatic callback evaluated after per-request overrides and
  /// before [screenRules] to resolve an owning screen name dynamically.
  final ScreenNameResolver? screenResolver;

  /// Key inspected inside Dio `RequestOptions.extra` for per-request screen
  /// overrides (defaults to `'inspector_screen'`).
  final String screenExtraKey;

  /// Default visual theme of the In-App Inspector UI (`true` = dark developer theme).
  final bool darkMode;

  ApiInspectorConfig copyWith({
    bool? enabled,
    bool? showConsoleLogs,
    bool? captureAppConsoleLogs,
    bool? useColoredConsoleLogs,
    bool? showRequest,
    bool? showResponse,
    bool? showHeaders,
    bool? captureHeaders,
    bool? showRequestBody,
    bool? showResponseBody,
    bool? enableScreenTracking,
    bool? enableCallerTracking,
    String? hostPackageName,
    List<String>? ignoredCallerClasses,
    String? callerExtraKey,
    bool? trackPopupRoutes,
    bool? enableDashboard,
    bool? showFloatingButton,
    bool? enableHttpOverrides,
    int? maxRequests,
    int? maxConsoleLogs,
    int? maxWebSocketEvents,
    int? maxBodyBytes,
    int? maxCollectionItems,
    Duration? slowRequestThreshold,
    bool? enableDuplicateDetection,
    Duration? duplicateWindow,
    bool? enableGraphQlDetection,
    bool? enableMocking,
    List<MockRule>? initialMockRules,
    bool? enableRequestReplay,
    CustomReplayHandler? replayHandler,
    bool? captureErrors,
    bool? captureStreamBodies,
    List<String>? sensitiveHeaders,
    List<String>? sensitiveKeys,
    String? maskPlaceholder,
    String? defaultScreenName,
    RouteNameExtractor? routeNameExtractor,
    Map<String, String>? screenRules,
    ScreenNameResolver? screenResolver,
    String? screenExtraKey,
    bool? darkMode,
  }) {
    return ApiInspectorConfig(
      enabled: enabled ?? this.enabled,
      showConsoleLogs: showConsoleLogs ?? this.showConsoleLogs,
      captureAppConsoleLogs:
          captureAppConsoleLogs ?? this.captureAppConsoleLogs,
      useColoredConsoleLogs:
          useColoredConsoleLogs ?? this.useColoredConsoleLogs,
      showRequest: showRequest ?? this.showRequest,
      showResponse: showResponse ?? this.showResponse,
      showHeaders: showHeaders ?? this.showHeaders,
      captureHeaders: captureHeaders ?? this.captureHeaders,
      showRequestBody: showRequestBody ?? this.showRequestBody,
      showResponseBody: showResponseBody ?? this.showResponseBody,
      enableScreenTracking: enableScreenTracking ?? this.enableScreenTracking,
      enableCallerTracking: enableCallerTracking ?? this.enableCallerTracking,
      hostPackageName: hostPackageName ?? this.hostPackageName,
      ignoredCallerClasses: ignoredCallerClasses ?? this.ignoredCallerClasses,
      callerExtraKey: callerExtraKey ?? this.callerExtraKey,
      trackPopupRoutes: trackPopupRoutes ?? this.trackPopupRoutes,
      enableDashboard: enableDashboard ?? this.enableDashboard,
      showFloatingButton: showFloatingButton ?? this.showFloatingButton,
      enableHttpOverrides: enableHttpOverrides ?? this.enableHttpOverrides,
      maxRequests: maxRequests ?? this.maxRequests,
      maxConsoleLogs: maxConsoleLogs ?? this.maxConsoleLogs,
      maxWebSocketEvents: maxWebSocketEvents ?? this.maxWebSocketEvents,
      maxBodyBytes: maxBodyBytes ?? this.maxBodyBytes,
      maxCollectionItems: maxCollectionItems ?? this.maxCollectionItems,
      slowRequestThreshold: slowRequestThreshold ?? this.slowRequestThreshold,
      enableDuplicateDetection:
          enableDuplicateDetection ?? this.enableDuplicateDetection,
      duplicateWindow: duplicateWindow ?? this.duplicateWindow,
      enableGraphQlDetection:
          enableGraphQlDetection ?? this.enableGraphQlDetection,
      enableMocking: enableMocking ?? this.enableMocking,
      initialMockRules: initialMockRules ?? this.initialMockRules,
      enableRequestReplay: enableRequestReplay ?? this.enableRequestReplay,
      replayHandler: replayHandler ?? this.replayHandler,
      captureErrors: captureErrors ?? this.captureErrors,
      captureStreamBodies: captureStreamBodies ?? this.captureStreamBodies,
      sensitiveHeaders: sensitiveHeaders ?? this.sensitiveHeaders,
      sensitiveKeys: sensitiveKeys ?? this.sensitiveKeys,
      maskPlaceholder: maskPlaceholder ?? this.maskPlaceholder,
      defaultScreenName: defaultScreenName ?? this.defaultScreenName,
      routeNameExtractor: routeNameExtractor ?? this.routeNameExtractor,
      screenRules: screenRules ?? this.screenRules,
      screenResolver: screenResolver ?? this.screenResolver,
      screenExtraKey: screenExtraKey ?? this.screenExtraKey,
      darkMode: darkMode ?? this.darkMode,
    );
  }
}
