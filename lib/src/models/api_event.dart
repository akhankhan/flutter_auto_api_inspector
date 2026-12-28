import 'package:flutter/foundation.dart';

import '../utils/curl_generator.dart';
import 'api_error.dart';
import 'api_request.dart';
import 'api_response.dart';
import 'caller_info.dart';
import 'duplicate_info.dart';
import 'graphql_info.dart';
import 'mock_rule.dart';

/// Lifecycle status of a single tracked API request.
enum ApiEventStatus {
  pending,
  success,
  error,
  cancelled,
}

/// Indicates how [ApiEvent.screenName] was determined via the 3-level
/// screen resolution priority chain.
enum ScreenResolutionSource {
  /// Priority 1: Explicit per-request tag (Dio `extra` or `ApiInspector.withScreen`).
  requestOverride,

  /// Priority 2: Automatic URL-to-Screen mapping (`screenRules` or `screenResolver`).
  urlRule,

  /// Priority 3: Active Flutter route captured from `NavigatorObserver` / `setCurrentScreen`.
  activeRoute,
}

extension ScreenResolutionSourceX on ScreenResolutionSource {
  String get label {
    switch (this) {
      case ScreenResolutionSource.requestOverride:
        return 'Per-request override';
      case ScreenResolutionSource.urlRule:
        return 'URL screen rule';
      case ScreenResolutionSource.activeRoute:
        return 'Active route';
    }
  }
}

/// Complete record representing one API call lifecycle (request + response/error)
/// correlated by a unique [id] and bound to its owning [screenName].
@immutable
class ApiEvent {
  const ApiEvent({
    required this.id,
    required this.screenName,
    required this.request,
    required this.timestamp,
    required this.status,
    this.triggeredFromScreen,
    this.screenSource = ScreenResolutionSource.activeRoute,
    this.routePath,
    this.caller,
    this.duplicateInfo,
    this.duplicateSignature,
    this.replayedFromEventId,
    this.graphQl,
    this.mockInfo,
    this.response,
    this.error,
    this.duration,
  });

  /// Unique identifier generated when the request starts.
  final String id;

  /// Resolved owning Flutter screen name (Priority: Override -> URL Rule -> Active Route).
  final String screenName;

  /// Actual active Flutter screen at the exact moment this call was fired.
  /// Differs from [screenName] when the request was prefetched from another screen.
  final String? triggeredFromScreen;

  /// How [screenName] was resolved.
  final ScreenResolutionSource screenSource;

  /// Raw route path if available (e.g. `/orders/42`).
  final String? routePath;

  /// Automatically captured Controller / Bloc / ViewModel and UI Widget call
  /// origin from the Dart stack trace at request initiation time.
  final CallerInfo? caller;

  /// Populated when an identical API call was fired again within the
  /// configured duplicate detection window (`2x Duplicate`, `3x Duplicate`, ...).
  final DuplicateInfo? duplicateInfo;

  /// Canonical request fingerprint used internally for fast duplicate matching.
  final String? duplicateSignature;

  /// Original [ApiEvent.id] when this event was triggered via Inspector Replay.
  final String? replayedFromEventId;

  /// Parsed GraphQL operation metadata (`operationType`, `operationName`,
  /// variables, batched operations, and response errors) when detected.
  final GraphQlOperationInfo? graphQl;

  /// Populated when this request was intercepted by an active API Mocking or
  /// Chaos Testing rule.
  final MockMatchInfo? mockInfo;

  /// Outgoing request data.
  final ApiRequestData request;

  /// Incoming response data once received.
  final ApiResponseData? response;

  /// Error details if the call failed, timed out, or returned non-2xx.
  final ApiErrorData? error;

  /// Timestamp when the request started.
  final DateTime timestamp;

  /// Total execution duration from request start to completion/failure.
  final Duration? duration;

  /// Current lifecycle status.
  final ApiEventStatus status;

  // Convenience accessors aligned with the PRD data model.
  String get url => request.url;
  String get method => request.method;
  Map<String, dynamic> get requestHeaders => request.headers;
  Map<String, dynamic> get queryParameters => request.queryParameters;
  dynamic get requestBody => request.body;
  int? get statusCode => response?.statusCode ?? error?.statusCode;
  Map<String, dynamic> get responseHeaders =>
      response?.headers ?? const <String, dynamic>{};
  dynamic get responseBody => response?.body;
  String? get errorMessage => error?.message;
  String? get callerName => caller?.displayLabel;
  String? get uiCallerName => caller?.uiDisplayLabel;

  bool get isPending => status == ApiEventStatus.pending;
  bool get isSuccess => status == ApiEventStatus.success;
  bool get isError => status == ApiEventStatus.error;
  bool get isCancelled => status == ApiEventStatus.cancelled;

  /// True when this request was flagged as a redundant/duplicate call within
  /// the duplicate detection window.
  bool get isDuplicate => duplicateInfo != null;

  /// Occurrence count within the duplicate burst (`1` for unique calls, `2+`
  /// for flagged duplicates).
  int get duplicateCount => duplicateInfo?.occurrenceCount ?? 1;

  /// True when this request was manually dispatched from the Inspector Replay
  /// or Edit & Replay feature.
  bool get isReplayed =>
      replayedFromEventId != null && replayedFromEventId!.isNotEmpty;

  /// True when this request was detected as a GraphQL operation.
  bool get isGraphQl => graphQl != null;

  /// True when this request was intercepted by an active Mock / Chaos rule.
  bool get isMocked => mockInfo != null;

  /// Primary display label shown in request lists and alerts:
  /// returns `query GetOrders` / `mutation UpdateProfile` for GraphQL calls,
  /// or the normalized URI path for REST calls.
  String get displayTitle => graphQl?.displayTitle ?? request.path;

  /// Canonical endpoint grouping key used by Response Diff Viewer to pair
  /// calls targeting the same REST endpoint or GraphQL operation.
  String get endpointKey =>
      graphQl?.operationKey ??
      '${method.toUpperCase()} ${request.host}${request.path}';

  /// True when this request was triggered on a different screen than its owner
  /// [screenName] (e.g. prefetching Profile data while on HomeScreen).
  bool get isPrefetched =>
      triggeredFromScreen != null &&
      triggeredFromScreen!.isNotEmpty &&
      triggeredFromScreen != screenName;

  /// Returns true when the completed request exceeded [threshold].
  bool isSlow(Duration threshold) {
    final d = duration;
    return d != null && d >= threshold;
  }

  /// Generates a reproducible, already-masked cURL command for this event.
  String toCurl() => CurlGenerator.generate(this);

  ApiEvent copyWith({
    String? id,
    String? screenName,
    String? triggeredFromScreen,
    ScreenResolutionSource? screenSource,
    String? routePath,
    CallerInfo? caller,
    DuplicateInfo? duplicateInfo,
    String? duplicateSignature,
    String? replayedFromEventId,
    GraphQlOperationInfo? graphQl,
    MockMatchInfo? mockInfo,
    ApiRequestData? request,
    ApiResponseData? response,
    ApiErrorData? error,
    DateTime? timestamp,
    Duration? duration,
    ApiEventStatus? status,
  }) {
    return ApiEvent(
      id: id ?? this.id,
      screenName: screenName ?? this.screenName,
      triggeredFromScreen: triggeredFromScreen ?? this.triggeredFromScreen,
      screenSource: screenSource ?? this.screenSource,
      routePath: routePath ?? this.routePath,
      caller: caller ?? this.caller,
      duplicateInfo: duplicateInfo ?? this.duplicateInfo,
      duplicateSignature: duplicateSignature ?? this.duplicateSignature,
      replayedFromEventId: replayedFromEventId ?? this.replayedFromEventId,
      graphQl: graphQl ?? this.graphQl,
      mockInfo: mockInfo ?? this.mockInfo,
      request: request ?? this.request,
      response: response ?? this.response,
      error: error ?? this.error,
      timestamp: timestamp ?? this.timestamp,
      duration: duration ?? this.duration,
      status: status ?? this.status,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'screenName': screenName,
        if (triggeredFromScreen != null)
          'triggeredFromScreen': triggeredFromScreen,
        'isPrefetched': isPrefetched,
        'screenSource': screenSource.name,
        if (routePath != null) 'routePath': routePath,
        if (caller != null) 'caller': caller!.toJson(),
        if (duplicateInfo != null) 'duplicate': duplicateInfo!.toJson(),
        if (replayedFromEventId != null)
          'replayedFromEventId': replayedFromEventId,
        if (graphQl != null) 'graphql': graphQl!.toJson(),
        if (mockInfo != null) 'mock': mockInfo!.toJson(),
        'status': status.name,
        'timestamp': timestamp.toIso8601String(),
        if (duration != null) 'durationMs': duration!.inMilliseconds,
        'request': request.toJson(),
        if (response != null) 'response': response!.toJson(),
        if (error != null) 'error': error!.toJson(),
      };
}
