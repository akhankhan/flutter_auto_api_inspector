import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/inspector_config.dart';
import '../logger/console_logger.dart';
import '../models/api_error.dart';
import '../models/api_event.dart';
import '../models/api_request.dart';
import '../models/api_response.dart';
import '../models/duplicate_info.dart';
import '../models/graphql_info.dart';
import '../models/mock_rule.dart';
import '../models/replay_request.dart';
import '../tracking/caller_resolver.dart';
import '../tracking/duplicate_detector.dart';
import '../tracking/graphql_parser.dart';
import '../tracking/screen_resolver.dart';
import '../tracking/screen_tracker.dart';
import '../utils/bug_report_generator.dart';
import '../utils/har_exporter.dart';
import '../utils/platform_utils.dart';
import 'mock_interceptor_service.dart';
import 'performance_monitor.dart';
import 'request_storage.dart';
import 'sensitive_data_filter.dart';

/// Central coordinator for API event lifecycle:
/// Request Started -> Capture Screen Context -> Pending -> Response/Error ->
/// Update Same Event -> Log & Notify Dashboard.
///
/// Every public method is defensively guarded so inspector issues can never
/// break or modify host application network requests.
class ApiEventManager {
  ApiEventManager({
    required ApiInspectorConfig config,
    required this.screenTracker,
    required this.storage,
    required this.consoleLogger,
    this.mockService,
    this.onReplaySnapshotCaptured,
  })  : _config = config,
        _filter = SensitiveDataFilter(config);

  ApiInspectorConfig _config;
  SensitiveDataFilter _filter;

  final ScreenTracker screenTracker;
  final RequestStorage storage;
  final ConsoleLogger consoleLogger;

  /// Optional In-App API Mocking & Chaos Mode registry.
  MockInterceptorService? mockService;

  /// Returns the first enabled [MockRule] matching [url] and [method], or
  /// `null` when mocking is disabled or no rule matches.
  MockRule? matchMockRule({required String url, required String method}) {
    if (!_config.enabled || !_config.enableMocking) return null;
    return mockService?.match(url: url, method: method);
  }

  /// Optional internal hook invoked whenever a request starts so the
  /// [RequestReplayService] can retain a bounded, in-memory-only replay snapshot.
  void Function(String eventId, ReplaySnapshot snapshot)?
      onReplaySnapshotCaptured;

  /// Reactive pause switch allowing developers to temporarily stop capturing
  /// new requests while inspecting existing history.
  final ValueNotifier<bool> isPausedNotifier = ValueNotifier<bool>(false);

  int _requestSequence = 0;

  ApiInspectorConfig get config => _config;
  SensitiveDataFilter get filter => _filter;
  bool get isPaused => isPausedNotifier.value;
  bool get isCapturing => _config.enabled && !isPausedNotifier.value;

  /// Updates active configuration dynamically.
  void updateConfig(ApiInspectorConfig config) {
    _config = config;
    _filter = SensitiveDataFilter(config);
    screenTracker.setDefaultScreenName(config.defaultScreenName);
    storage.updateLimits(
      maxRequests: config.maxRequests,
      maxConsoleLogs: config.maxConsoleLogs,
    );
  }

  void pause() {
    isPausedNotifier.value = true;
  }

  void resume() {
    isPausedNotifier.value = false;
  }

  void togglePause() {
    isPausedNotifier.value = !isPausedNotifier.value;
  }

  /// Records the start of an API request, capturing the active screen context
  /// immediately and returning a unique event ID used to correlate the response.
  String? recordRequestStart({
    required String url,
    required String method,
    Map<dynamic, dynamic>? headers,
    Map<dynamic, dynamic>? queryParameters,
    dynamic body,
    String? contentType,
    int? sizeBytes,
    bool isMultipart = false,
    List<MultipartFileMetadata> files = const <MultipartFileMetadata>[],
    String clientType = 'unknown',
    String? screenNameOverride,
    String? callerOverride,
    String? replayedFromEventId,
    MockMatchInfo? mockInfo,
    Object? clientAdapter,
    StackTrace? sourceStackTrace,
    StackTrace? fallbackStackTrace,
    DateTime? timestamp,
  }) {
    final resolvedReplayedFrom =
        replayedFromEventId ?? ReplayZoneContext.currentReplayedFromEventId;
    final isManualReplay =
        resolvedReplayedFrom != null && resolvedReplayedFrom.isNotEmpty;

    // Allow manual Inspector replays to record even while live background
    // monitoring is paused, as long as the inspector itself is enabled.
    if (!_config.enabled || (isPaused && !isManualReplay)) {
      return null;
    }

    try {
      _requestSequence++;
      final id = 'req_$_requestSequence';
      final startedAt = timestamp ?? DateTime.now();

      if (isManualReplay) {
        ReplayZoneContext.notifyCapturedEventId(id);
      }

      final callerInfo = CallerResolver.resolve(
        config: _config,
        primaryStack: sourceStackTrace,
        fallbackStack: fallbackStackTrace ?? StackTrace.current,
        explicitCallerOverride: callerOverride,
      );

      final routeContext =
          _config.enableScreenTracking ? screenTracker.captureContext() : null;
      var activeScreen = routeContext?.screenName ?? _config.defaultScreenName;

      // Upgrade fallback `UnknownScreen` to either the detected UI Widget class
      // (e.g. `Splash`) or a friendly `AppStartup` label when fired in `main()`
      // / `onInit()` before the first Flutter route is pushed.
      if (_config.enableScreenTracking &&
          !screenTracker.hasObservedScreen &&
          activeScreen == 'UnknownScreen') {
        final inferredUiScreen = callerInfo?.uiFrame?.cleanClassName;
        activeScreen = (inferredUiScreen != null && inferredUiScreen.isNotEmpty)
            ? inferredUiScreen
            : 'AppStartup';
      }

      final resolution = ScreenResolver.resolve(
        config: _config,
        url: url,
        method: method,
        activeScreen: activeScreen,
        explicitOverride: screenNameOverride,
      );

      final maskedUrl = _filter.maskUrl(url);
      final parsedUri = Uri.tryParse(maskedUrl);
      final rawUri = Uri.tryParse(url);

      final mergedRawQuery = <String, dynamic>{
        if (rawUri != null) ...rawUri.queryParameters,
        if (queryParameters != null)
          ...queryParameters.map((k, v) => MapEntry(k.toString(), v)),
      };
      final mergedQuery = <String, dynamic>{
        if (parsedUri != null) ...parsedUri.queryParameters,
        if (queryParameters != null)
          ...queryParameters.map((k, v) => MapEntry(k.toString(), v)),
      };

      final maskedHeaders = _config.captureHeaders
          ? _filter.maskHeaders(headers)
          : const <String, dynamic>{};
      final maskedQuery = _filter.maskQueryParameters(mergedQuery);

      final BodySanitizationResult bodyResult = _config.showRequestBody
          ? _filter.sanitizeBody(body, knownSizeBytes: sizeBytes)
          : const BodySanitizationResult(
              body: null,
              sizeBytes: null,
              isTruncated: false,
            );

      final normalizedMethod = method.trim().toUpperCase();
      final requestData = ApiRequestData(
        url: maskedUrl,
        method: normalizedMethod,
        uri: parsedUri,
        headers: maskedHeaders,
        queryParameters: maskedQuery,
        body: bodyResult.body,
        contentType: contentType ?? _findHeader(maskedHeaders, 'content-type'),
        sizeBytes: bodyResult.sizeBytes ?? sizeBytes,
        isMultipart: isMultipart,
        files: files,
        isTruncated: bodyResult.isTruncated,
        clientType: clientType,
        timestamp: startedAt,
      );

      final duplicateSignature = DuplicateDetector.buildSignature(
        method: normalizedMethod,
        url: maskedUrl,
        queryParameters: maskedQuery,
        body: bodyResult.body,
      );

      GraphQlOperationInfo? graphQlInfo;
      if (_config.enableGraphQlDetection) {
        graphQlInfo = GraphQlParser.parseRequest(
          method: normalizedMethod,
          url: maskedUrl,
          queryParameters: maskedQuery,
          body: bodyResult.body,
          contentType: requestData.contentType,
        );
      }

      DuplicateInfo? duplicateInfo;
      if (_config.enableDuplicateDetection && !isManualReplay) {
        duplicateInfo = DuplicateDetector.detect(
          signature: duplicateSignature,
          startedAt: startedAt,
          recentEvents: storage.events,
          window: _config.duplicateWindow,
        );
      }

      if (_config.enableRequestReplay && onReplaySnapshotCaptured != null) {
        final rawHeadersMap = <String, dynamic>{
          if (headers != null)
            ...headers.map((k, v) => MapEntry(k.toString(), v)),
        };
        onReplaySnapshotCaptured!(
          id,
          ReplaySnapshot(
            url: url,
            method: normalizedMethod,
            rawHeaders: rawHeadersMap,
            rawQueryParameters: mergedRawQuery,
            rawBody: body,
            contentType:
                contentType ?? _findHeader(rawHeadersMap, 'content-type'),
            isMultipart: isMultipart,
            clientType: clientType,
            clientAdapter: clientAdapter,
          ),
        );
      }

      final event = ApiEvent(
        id: id,
        screenName: resolution.screenName,
        triggeredFromScreen: resolution.triggeredFromScreen,
        screenSource: resolution.source,
        routePath: routeContext?.routePath,
        caller: callerInfo,
        duplicateInfo: duplicateInfo,
        duplicateSignature: duplicateSignature,
        replayedFromEventId: isManualReplay ? resolvedReplayedFrom : null,
        graphQl: graphQlInfo,
        mockInfo: mockInfo,
        request: requestData,
        timestamp: startedAt,
        status: ApiEventStatus.pending,
      );

      storage.upsertEvent(event);
      consoleLogger.logRequest(event);
      return id;
    } catch (_) {
      return null;
    }
  }

  /// Updates an in-flight event with its received HTTP response.
  /// Non-2xx status codes (`>= 400`) are automatically classified as HTTP errors
  /// while preserving the response payload.
  void recordResponse({
    required String? eventId,
    int? statusCode,
    String? statusMessage,
    Map<dynamic, dynamic>? headers,
    dynamic body,
    String? contentType,
    int? sizeBytes,
    bool isStream = false,
    DateTime? receivedAt,
  }) {
    if (eventId == null || !_config.enabled) return;

    try {
      final existing = storage.getEventById(eventId);
      if (existing == null) return;

      final completedAt = receivedAt ?? DateTime.now();
      final duration = completedAt.difference(existing.timestamp);

      final maskedHeaders = _config.captureHeaders
          ? _filter.maskHeaders(headers)
          : const <String, dynamic>{};

      final BodySanitizationResult bodyResult;
      if (!_config.showResponseBody) {
        bodyResult = BodySanitizationResult(
          body: null,
          sizeBytes: sizeBytes,
          isTruncated: false,
        );
      } else if (isStream && !_config.captureStreamBodies) {
        bodyResult = BodySanitizationResult(
          body: '<Streamed response: body capture disabled by default>',
          sizeBytes: sizeBytes,
          isTruncated: false,
        );
      } else {
        bodyResult = _filter.sanitizeBody(body, knownSizeBytes: sizeBytes);
      }

      final responseData = ApiResponseData(
        statusCode: statusCode,
        statusMessage: statusMessage,
        headers: maskedHeaders,
        body: bodyResult.body,
        contentType: contentType ?? _findHeader(maskedHeaders, 'content-type'),
        sizeBytes: bodyResult.sizeBytes ?? sizeBytes,
        isTruncated: bodyResult.isTruncated,
        isStream: isStream,
        receivedAt: completedAt,
      );

      final isHttpFailure = statusCode != null && statusCode >= 400;
      final ApiErrorData? httpError = (isHttpFailure && _config.captureErrors)
          ? ApiErrorData.fromStatusCode(
              statusCode,
              message: statusMessage,
              timestamp: completedAt,
            )
          : null;

      final updatedGraphQl = existing.graphQl?.copyWith(
        graphQlErrors: GraphQlParser.extractResponseErrors(
          bodyResult.body,
        ),
      );

      final updated = existing.copyWith(
        graphQl: updatedGraphQl,
        response: responseData,
        error: httpError,
        duration: duration.isNegative ? Duration.zero : duration,
        status: isHttpFailure ? ApiEventStatus.error : ApiEventStatus.success,
      );

      storage.upsertEvent(updated);
      consoleLogger.logCompletion(updated);
    } catch (_) {
      // Never fail host app network calls.
    }
  }

  /// Updates an in-flight event with an exception or HTTP error response.
  void recordError({
    required String? eventId,
    required Object error,
    StackTrace? stackTrace,
    ApiErrorCategory? category,
    String? message,
    int? statusCode,
    String? statusMessage,
    Map<dynamic, dynamic>? responseHeaders,
    dynamic responseBody,
    int? responseSizeBytes,
    bool isCancelled = false,
    DateTime? failedAt,
  }) {
    if (eventId == null || !_config.enabled || !_config.captureErrors) return;

    try {
      final existing = storage.getEventById(eventId);
      if (existing == null) return;

      final errorTime = failedAt ?? DateTime.now();
      final duration = errorTime.difference(existing.timestamp);

      ApiResponseData? responseData = existing.response;
      if (statusCode != null ||
          responseBody != null ||
          (responseHeaders != null && responseHeaders.isNotEmpty)) {
        final maskedHeaders = _config.captureHeaders
            ? _filter.maskHeaders(responseHeaders)
            : const <String, dynamic>{};
        final bodyResult = _config.showResponseBody
            ? _filter.sanitizeBody(
                responseBody,
                knownSizeBytes: responseSizeBytes,
              )
            : BodySanitizationResult(
                body: null,
                sizeBytes: responseSizeBytes,
                isTruncated: false,
              );
        responseData = ApiResponseData(
          statusCode: statusCode,
          statusMessage: statusMessage,
          headers: maskedHeaders,
          body: bodyResult.body,
          contentType: _findHeader(maskedHeaders, 'content-type'),
          sizeBytes: bodyResult.sizeBytes ?? responseSizeBytes,
          isTruncated: bodyResult.isTruncated,
          receivedAt: errorTime,
        );
      }

      final apiError = ApiErrorData.fromException(
        error,
        stackTrace: stackTrace,
        statusCode: statusCode,
        category: isCancelled ? ApiErrorCategory.cancelled : category,
        message: message,
        timestamp: errorTime,
      );

      final updated = existing.copyWith(
        response: responseData,
        error: apiError,
        duration: duration.isNegative ? Duration.zero : duration,
        status: isCancelled || apiError.category == ApiErrorCategory.cancelled
            ? ApiEventStatus.cancelled
            : ApiEventStatus.error,
      );

      storage.upsertEvent(updated);
      consoleLogger.logCompletion(updated);
    } catch (_) {
      // Never fail host app network calls.
    }
  }

  /// Exports captured history as a pretty-printed, sensitive-data-masked JSON string.
  String exportHistoryAsJson({bool includeConsoleLogs = false}) {
    final events = storage.events;
    final metrics = PerformanceMonitor.compute(
      events,
      slowThreshold: _config.slowRequestThreshold,
    );

    final rawPayload = <String, dynamic>{
      'exportedAt': DateTime.now().toIso8601String(),
      'platform': PlatformUtils.platformLabel,
      'summary': <String, dynamic>{
        'totalRequests': metrics.total,
        'successful': metrics.success,
        'failed': metrics.failed,
        'cancelled': metrics.cancelled,
        'pending': metrics.pending,
        'slowRequests': metrics.slow,
        'duplicateRequests': metrics.duplicates,
        'averageDurationMs': metrics.averageDuration?.inMilliseconds,
      },
      'events': events.map((e) => e.toJson()).toList(growable: false),
      if (includeConsoleLogs)
        'consoleLogs':
            storage.consoleLogs.map((e) => e.toJson()).toList(growable: false),
    };

    final maskedPayload = _filter.maskExportPayload(rawPayload);
    return const JsonEncoder.withIndent('  ').convert(maskedPayload);
  }

  /// Exports a single [ApiEvent] as masked JSON.
  String exportEventAsJson(ApiEvent event) {
    final maskedPayload = _filter.maskExportPayload(event.toJson());
    return const JsonEncoder.withIndent('  ').convert(maskedPayload);
  }

  /// Generates a ready-to-paste, sensitive-data-masked QA Bug Report
  /// (Slack / Jira / GitHub / WhatsApp Markdown) for [event].
  String generateBugReport(ApiEvent event) =>
      BugReportGenerator.generate(event);

  /// Exports captured history as a standard **HAR 1.2** JSON string
  /// (compatible with Chrome DevTools, Postman, and Charles Proxy).
  String exportHistoryAsHar({List<ApiEvent>? events}) {
    final list = events ?? storage.events;
    final rawHar = HarExporter.buildHarMap(list);
    final masked = _filter.maskExportPayload(rawHar);
    return const JsonEncoder.withIndent('  ').convert(masked);
  }

  static String? _findHeader(Map<String, dynamic> headers, String lowerName) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lowerName) {
        return entry.value?.toString();
      }
    }
    return null;
  }
}
