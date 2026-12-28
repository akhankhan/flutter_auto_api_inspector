import 'package:flutter/foundation.dart';

import 'caller_info.dart';

/// Event kind for a tracked WebSocket / Socket.IO real-time frame.
enum WebSocketEventType {
  connected,
  sent,
  received,
  error,
  closed,
}

extension WebSocketEventTypeX on WebSocketEventType {
  String get label {
    switch (this) {
      case WebSocketEventType.connected:
        return 'CONNECTED';
      case WebSocketEventType.sent:
        return 'SENT';
      case WebSocketEventType.received:
        return 'RECEIVED';
      case WebSocketEventType.error:
        return 'ERROR';
      case WebSocketEventType.closed:
        return 'CLOSED';
    }
  }
}

/// Captured WebSocket / Socket.IO lifecycle event or message frame.
@immutable
class WebSocketFrameEvent {
  const WebSocketFrameEvent({
    required this.id,
    required this.connectionId,
    required this.url,
    required this.type,
    required this.timestamp,
    required this.screenName,
    this.eventName,
    this.payload,
    this.sizeBytes,
    this.closeCode,
    this.closeReason,
    this.errorMessage,
    this.caller,
  });

  final String id;
  final String connectionId;
  final String url;
  final WebSocketEventType type;
  final DateTime timestamp;
  final String screenName;

  /// Optional named channel/event (e.g. Socket.IO `'order:updated'` or JSON `type`).
  final String? eventName;

  /// Already-masked message payload (Map, List, String, or binary summary).
  final dynamic payload;

  final int? sizeBytes;
  final int? closeCode;
  final String? closeReason;
  final String? errorMessage;
  final CallerInfo? caller;

  bool get isSent => type == WebSocketEventType.sent;
  bool get isReceived => type == WebSocketEventType.received;
  bool get isError => type == WebSocketEventType.error;
  bool get isLifecycle =>
      type == WebSocketEventType.connected || type == WebSocketEventType.closed;

  /// Host + path summary for compact tile display.
  String get shortUrl {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return url;
    return uri.path.isEmpty ? uri.host : '${uri.host}${uri.path}';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'connectionId': connectionId,
        'url': url,
        'type': type.name,
        'timestamp': timestamp.toIso8601String(),
        'screenName': screenName,
        if (eventName != null) 'eventName': eventName,
        if (payload != null) 'payload': payload,
        if (sizeBytes != null) 'sizeBytes': sizeBytes,
        if (closeCode != null) 'closeCode': closeCode,
        if (closeReason != null) 'closeReason': closeReason,
        if (errorMessage != null) 'errorMessage': errorMessage,
        if (caller != null) 'caller': caller!.toJson(),
      };
}
