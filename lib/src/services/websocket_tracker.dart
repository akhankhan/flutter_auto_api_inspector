import 'dart:async';

import '../core/inspector_config.dart';
import '../models/console_log_entry.dart';
import '../models/websocket_event.dart';
import '../tracking/caller_resolver.dart';
import '../tracking/screen_tracker.dart';
import '../utils/json_formatter.dart';
import 'request_storage.dart';
import 'sensitive_data_filter.dart';

/// Captures real-time WebSocket / Socket.IO connection lifecycles and message
/// frames with automatic sensitive-data masking, screen binding, and caller
/// tracking across Android, iOS, Web, and Desktop.
class WebSocketTracker {
  WebSocketTracker({
    required ApiInspectorConfig Function() getConfig,
    required bool Function() isPaused,
    required this.screenTracker,
    required this.storage,
    required void Function(
      String message, {
      ConsoleLogLevel level,
      String tag,
      String? screenName,
    }) logConsole,
  })  : _getConfig = getConfig,
        _isPaused = isPaused,
        _logConsole = logConsole;

  final ApiInspectorConfig Function() _getConfig;
  final bool Function() _isPaused;
  final ScreenTracker screenTracker;
  final RequestStorage storage;
  final void Function(
    String message, {
    ConsoleLogLevel level,
    String tag,
    String? screenName,
  }) _logConsole;

  final Map<String, String> _connectionUrls = <String, String>{};
  int _connectionSeq = 0;
  int _frameSeq = 0;

  bool get _isCapturing => _getConfig().enabled && !_isPaused();

  /// Opens and records a new WebSocket connection, returning its `connectionId`.
  String recordConnect(
    String url, {
    String? connectionId,
    Map<String, dynamic>? headers,
    DateTime? timestamp,
  }) {
    final id = connectionId ?? _nextConnectionId();
    final cfg = _getConfig();
    final filter = SensitiveDataFilter(cfg);
    final maskedUrl = filter.maskUrl(url);
    _connectionUrls[id] = maskedUrl;

    if (!_isCapturing) return id;

    final maskedHeaders = headers != null && headers.isNotEmpty
        ? filter.maskHeaders(headers)
        : null;
    _record(
      connectionId: id,
      url: maskedUrl,
      type: WebSocketEventType.connected,
      payload: maskedHeaders,
      timestamp: timestamp,
    );
    return id;
  }

  /// Records an outgoing WebSocket / Socket.IO frame.
  void recordSend(
    String connectionId,
    dynamic payload, {
    String? url,
    String? eventName,
    DateTime? timestamp,
  }) {
    if (!_isCapturing) return;
    _record(
      connectionId: connectionId,
      url: url,
      type: WebSocketEventType.sent,
      eventName: eventName,
      payload: payload,
      timestamp: timestamp,
    );
  }

  /// Records an incoming WebSocket / Socket.IO frame.
  void recordReceive(
    String connectionId,
    dynamic payload, {
    String? url,
    String? eventName,
    DateTime? timestamp,
  }) {
    if (!_isCapturing) return;
    _record(
      connectionId: connectionId,
      url: url,
      type: WebSocketEventType.received,
      eventName: eventName,
      payload: payload,
      timestamp: timestamp,
    );
  }

  /// Records a WebSocket transport or protocol error.
  void recordError(
    String connectionId,
    Object error, {
    String? url,
    DateTime? timestamp,
  }) {
    if (!_isCapturing) return;
    _record(
      connectionId: connectionId,
      url: url,
      type: WebSocketEventType.error,
      errorMessage: error.toString(),
      timestamp: timestamp,
    );
  }

  /// Records a WebSocket connection closure.
  void recordClose(
    String connectionId, {
    int? code,
    String? reason,
    String? url,
    DateTime? timestamp,
  }) {
    if (!_isCapturing) return;
    _record(
      connectionId: connectionId,
      url: url,
      type: WebSocketEventType.closed,
      closeCode: code,
      closeReason: reason,
      timestamp: timestamp,
    );
  }

  /// Creates an ergonomic session handle for monitoring a single WebSocket or
  /// Socket.IO connection with 1-line `send()`, `receive()`, and `wrapStream()`.
  ApiInspectorWebSocketSession openSession(
    String url, {
    String? connectionId,
    Map<String, dynamic>? headers,
  }) {
    final id = recordConnect(
      url,
      connectionId: connectionId,
      headers: headers,
    );
    return ApiInspectorWebSocketSession._(
      tracker: this,
      connectionId: id,
      url: _connectionUrls[id] ?? url,
    );
  }

  void clear() {
    _connectionUrls.clear();
  }

  void _record({
    required String connectionId,
    required WebSocketEventType type,
    String? url,
    String? eventName,
    dynamic payload,
    int? closeCode,
    String? closeReason,
    String? errorMessage,
    DateTime? timestamp,
  }) {
    try {
      final cfg = _getConfig();
      final filter = SensitiveDataFilter(cfg);

      final resolvedUrl = url != null
          ? filter.maskUrl(url)
          : (_connectionUrls[connectionId] ?? connectionId);
      _connectionUrls.putIfAbsent(connectionId, () => resolvedUrl);

      final sanitized = payload != null
          ? filter.sanitizeBody(payload)
          : const BodySanitizationResult(
              body: null,
              sizeBytes: null,
              isTruncated: false,
            );

      final inferredEventName = eventName ?? _inferEventName(sanitized.body);
      final screenName = cfg.enableScreenTracking
          ? screenTracker.currentScreen
          : cfg.defaultScreenName;
      final caller = cfg.enableCallerTracking
          ? CallerResolver.resolve(
              config: cfg,
              fallbackStack: StackTrace.current,
            )
          : null;

      _frameSeq++;
      final frame = WebSocketFrameEvent(
        id: 'ws_$_frameSeq',
        connectionId: connectionId,
        url: resolvedUrl,
        type: type,
        timestamp: timestamp ?? DateTime.now(),
        screenName: screenName,
        eventName: inferredEventName,
        payload: sanitized.body,
        sizeBytes: sanitized.sizeBytes ??
            (sanitized.body != null
                ? JsonFormatter.estimateByteSize(sanitized.body)
                : null),
        closeCode: closeCode,
        closeReason: closeReason,
        errorMessage: errorMessage,
        caller: caller,
      );

      storage.addWebSocketEvent(frame);

      if (cfg.showConsoleLogs) {
        final evLabel =
            inferredEventName != null ? ' [$inferredEventName]' : '';
        final detail = errorMessage ??
            (closeCode != null
                ? 'code=$closeCode ${closeReason ?? ''}'.trim()
                : (sanitized.body != null
                    ? JsonFormatter.previewPrint(sanitized.body, maxChars: 140)
                    : ''));
        _logConsole(
          'WS ${type.label}$evLabel ${frame.shortUrl}'
          '${detail.isNotEmpty ? ' • $detail' : ''}',
          level: type == WebSocketEventType.error
              ? ConsoleLogLevel.error
              : ConsoleLogLevel.info,
          tag: 'WS',
          screenName: screenName,
        );
      }
    } catch (_) {
      // Never fail host app real-time sockets.
    }
  }

  String _nextConnectionId() {
    _connectionSeq++;
    return 'sock_$_connectionSeq';
  }

  static String? _inferEventName(dynamic body) {
    if (body is Map) {
      for (final key in const <String>['event', 'type', 'action', 'topic']) {
        final val = body[key];
        if (val is String && val.trim().isNotEmpty && val.length <= 64) {
          return val.trim();
        }
      }
    }
    return null;
  }
}

/// Lightweight handle bound to one WebSocket / Socket.IO connection for
/// effortless `send()`, `receive()`, `error()`, `close()`, and `wrapStream()`.
class ApiInspectorWebSocketSession {
  ApiInspectorWebSocketSession._({
    required WebSocketTracker tracker,
    required this.connectionId,
    required this.url,
  }) : _tracker = tracker;

  final WebSocketTracker _tracker;
  final String connectionId;
  final String url;

  void send(dynamic payload, {String? eventName}) => _tracker
      .recordSend(connectionId, payload, url: url, eventName: eventName);

  void receive(dynamic payload, {String? eventName}) => _tracker.recordReceive(
        connectionId,
        payload,
        url: url,
        eventName: eventName,
      );

  void error(Object err) => _tracker.recordError(connectionId, err, url: url);

  void close({int? code, String? reason}) =>
      _tracker.recordClose(connectionId, code: code, reason: reason, url: url);

  /// Passively taps an incoming WebSocket [Stream] (e.g. `channel.stream`)
  /// so every received frame, error, and close event is recorded automatically.
  Stream<T> wrapStream<T>(Stream<T> stream) {
    return stream.transform<T>(
      StreamTransformer<T, T>.fromHandlers(
        handleData: (data, sink) {
          receive(data);
          sink.add(data);
        },
        handleError: (err, st, sink) {
          error(err);
          sink.addError(err, st);
        },
        handleDone: (sink) {
          close();
          sink.close();
        },
      ),
    );
  }
}
