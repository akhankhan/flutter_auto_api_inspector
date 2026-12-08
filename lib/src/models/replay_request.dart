import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api_event.dart';

/// Editable HTTP request specification used by 1-tap **Replay** and
/// **Edit & Replay** (Mini Postman) flows.
@immutable
class ReplayRequestSpec {
  const ReplayRequestSpec({
    required this.method,
    required this.url,
    this.headers = const <String, String>{},
    this.queryParameters = const <String, String>{},
    this.body,
    this.contentType,
  });

  /// Uppercase HTTP method (GET, POST, PUT, PATCH, DELETE, HEAD, OPTIONS).
  final String method;

  /// Target endpoint URL (with or without query string).
  final String url;

  /// Request headers to send (entries matching `config.maskPlaceholder` are
  /// transparently restored from the in-memory session snapshot when unchanged).
  final Map<String, String> headers;

  /// Query parameters to append/merge onto [url].
  final Map<String, String> queryParameters;

  /// Request payload (`Map`, `List`, `String`, or `null`).
  final dynamic body;

  /// Optional Content-Type override.
  final String? contentType;

  ReplayRequestSpec copyWith({
    String? method,
    String? url,
    Map<String, String>? headers,
    Map<String, String>? queryParameters,
    dynamic body,
    bool clearBody = false,
    String? contentType,
    bool clearContentType = false,
  }) {
    return ReplayRequestSpec(
      method: method ?? this.method,
      url: url ?? this.url,
      headers: headers ?? this.headers,
      queryParameters: queryParameters ?? this.queryParameters,
      body: clearBody ? null : (body ?? this.body),
      contentType: clearContentType ? null : (contentType ?? this.contentType),
    );
  }
}

/// Outcome returned after executing a replayed HTTP request.
@immutable
class ReplayResult {
  const ReplayResult({
    required this.success,
    required this.duration,
    this.eventId,
    this.statusCode,
    this.errorMessage,
  });

  /// Newly created [ApiEvent.id] captured in [RequestStorage], if recorded.
  final String? eventId;

  /// HTTP status code received from the replayed call, if any.
  final int? statusCode;

  /// True when the replayed call completed with a non-error (2xx/3xx) status.
  final bool success;

  /// Human-readable error message when the replayed call failed or errored.
  final String? errorMessage;

  /// Wall-clock duration of the replay execution.
  final Duration duration;
}

/// Optional custom replay executor callback allowing apps with custom transport
/// layers to handle Inspector replays directly.
typedef CustomReplayHandler = Future<ReplayResult> Function(
  ApiEvent originalEvent,
  ReplayRequestSpec request,
);

/// In-memory-only (never exported or logged) snapshot of raw request data
/// retained solely for authenticated in-app request replay during debug sessions.
class ReplaySnapshot {
  ReplaySnapshot({
    required this.url,
    required this.method,
    required this.rawHeaders,
    required this.rawQueryParameters,
    required this.rawBody,
    required this.contentType,
    required this.isMultipart,
    required this.clientType,
    Object? clientAdapter,
  }) : clientAdapterRef =
            clientAdapter != null ? WeakReference<Object>(clientAdapter) : null;

  final String url;
  final String method;
  final Map<String, dynamic> rawHeaders;
  final Map<String, dynamic> rawQueryParameters;
  final dynamic rawBody;
  final String? contentType;
  final bool isMultipart;
  final String clientType;

  /// Weak reference to the original `Dio` or `ApiInspectorHttpClient` adapter
  /// so replays reuse custom adapters/interceptors without retaining memory.
  final WeakReference<Object>? clientAdapterRef;
}

/// Zone-propagated context tagging HTTP requests dispatched by the Inspector's
/// Replay engine across `Dio`, `package:http`, and `dart:io`.
class ReplayZoneContext {
  const ReplayZoneContext._();

  static final Object _replayedFromKey = Object();
  static final Object _eventIdSinkKey = Object();

  /// Returns the originating [ApiEvent.id] if the current execution is inside
  /// an Inspector replay zone.
  static String? get currentReplayedFromEventId {
    final value = Zone.current[_replayedFromKey];
    return value is String && value.isNotEmpty ? value : null;
  }

  /// Reports the newly generated [eventId] back to the active replay runner.
  static void notifyCapturedEventId(String eventId) {
    final sink = Zone.current[_eventIdSinkKey];
    if (sink is void Function(String)) {
      sink(eventId);
    }
  }

  /// Runs [body] inside a Zone tagged with [replayedFromEventId] and an
  /// [onEventIdCaptured] hook.
  static R run<R>({
    required String replayedFromEventId,
    required void Function(String eventId) onEventIdCaptured,
    required R Function() body,
  }) {
    return runZoned<R>(
      body,
      zoneValues: <Object, Object?>{
        _replayedFromKey: replayedFromEventId,
        _eventIdSinkKey: onEventIdCaptured,
      },
    );
  }
}
