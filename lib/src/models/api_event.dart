import 'package:flutter/foundation.dart';

import '../utils/curl_generator.dart';
import 'api_error.dart';
import 'api_request.dart';
import 'api_response.dart';

/// Lifecycle status of a single tracked API request.
enum ApiEventStatus {
  pending,
  success,
  error,
  cancelled,
}

/// Complete record representing one API call lifecycle (request + response/error)
/// correlated by a unique [id] and bound to the originating [screenName].
@immutable
class ApiEvent {
  const ApiEvent({
    required this.id,
    required this.screenName,
    required this.request,
    required this.timestamp,
    required this.status,
    this.routePath,
    this.response,
    this.error,
    this.duration,
  });

  /// Unique identifier generated when the request starts.
  final String id;

  /// Flutter screen name captured at request START time.
  final String screenName;

  /// Raw route path if available (e.g. `/orders/42`).
  final String? routePath;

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

  bool get isPending => status == ApiEventStatus.pending;
  bool get isSuccess => status == ApiEventStatus.success;
  bool get isError => status == ApiEventStatus.error;
  bool get isCancelled => status == ApiEventStatus.cancelled;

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
    String? routePath,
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
      routePath: routePath ?? this.routePath,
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
        if (routePath != null) 'routePath': routePath,
        'status': status.name,
        'timestamp': timestamp.toIso8601String(),
        if (duration != null) 'durationMs': duration!.inMilliseconds,
        'request': request.toJson(),
        if (response != null) 'response': response!.toJson(),
        if (error != null) 'error': error!.toJson(),
      };
}
