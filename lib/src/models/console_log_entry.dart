import 'package:flutter/foundation.dart';

/// Severity / source level for entries shown in the In-App Debug Console.
enum ConsoleLogLevel {
  api,
  debug,
  info,
  warning,
  error,
}

extension ConsoleLogLevelX on ConsoleLogLevel {
  String get label {
    switch (this) {
      case ConsoleLogLevel.api:
        return 'API';
      case ConsoleLogLevel.debug:
        return 'DEBUG';
      case ConsoleLogLevel.info:
        return 'INFO';
      case ConsoleLogLevel.warning:
        return 'WARN';
      case ConsoleLogLevel.error:
        return 'ERROR';
    }
  }
}

/// Single log line displayed in the In-App Debug Console tab.
@immutable
class ConsoleLogEntry {
  const ConsoleLogEntry({
    required this.id,
    required this.timestamp,
    required this.level,
    required this.tag,
    required this.message,
    this.screenName,
    this.relatedEventId,
    this.stackTrace,
  });

  final String id;
  final DateTime timestamp;
  final ConsoleLogLevel level;
  final String tag;
  final String message;
  final String? screenName;
  final String? relatedEventId;
  final String? stackTrace;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'level': level.name,
        'tag': tag,
        'message': message,
        if (screenName != null) 'screenName': screenName,
        if (relatedEventId != null) 'relatedEventId': relatedEventId,
        if (stackTrace != null) 'stackTrace': stackTrace,
      };
}
