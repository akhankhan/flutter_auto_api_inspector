import '../core/inspector_config.dart';
import '../models/api_error.dart';
import '../models/api_event.dart';
import '../utils/duration_formatter.dart';
import '../utils/json_formatter.dart';

/// Formats [ApiEvent] records into clean, structured console log blocks.
class LogFormatter {
  const LogFormatter._();

  static const String _reset = '\x1B[0m';
  static const String _cyan = '\x1B[36m';
  static const String _green = '\x1B[32m';
  static const String _yellow = '\x1B[33m';
  static const String _red = '\x1B[31m';
  static const String _dim = '\x1B[90m';

  /// Formats an outgoing request event.
  static String formatRequest(
    ApiEvent event,
    ApiInspectorConfig config, {
    bool allowAnsi = false,
  }) {
    final buffer = StringBuffer();
    final c = allowAnsi && config.useColoredConsoleLogs;
    final accent = c ? _cyan : '';
    final dim = c ? _dim : '';
    final reset = c ? _reset : '';

    final prefetchInfo = event.isPrefetched
        ? ' [Prefetched from ${event.triggeredFromScreen}]'
        : '';
    buffer.writeln(
      '$accent[API INSPECTOR]$reset Screen: ${event.screenName}$prefetchInfo '
      '$dim(${event.id} • ${event.request.clientType})$reset',
    );

    if (config.showRequest) {
      buffer.writeln('$accent[REQUEST]$reset ${event.method} ${event.url}');
      if (config.showHeaders && event.requestHeaders.isNotEmpty) {
        buffer.writeln(
          '$dim[HEADERS]$reset ${JsonFormatter.compactPrint(event.requestHeaders)}',
        );
      }
      if (config.showRequestBody && event.requestBody != null) {
        buffer.writeln(
          '[BODY] ${_previewBody(event.requestBody, maxChars: 1200)}',
        );
      }
    }

    return buffer.toString().trimRight();
  }

  /// Formats a completed response or failed API event.
  static String formatCompletion(
    ApiEvent event,
    ApiInspectorConfig config, {
    bool allowAnsi = false,
  }) {
    final buffer = StringBuffer();
    final c = allowAnsi && config.useColoredConsoleLogs;
    final reset = c ? _reset : '';
    final dim = c ? _dim : '';

    final isSlow = event.isSlow(config.slowRequestThreshold);
    final statusColor = !c
        ? ''
        : event.isError
            ? _red
            : event.isCancelled
                ? _yellow
                : isSlow
                    ? _yellow
                    : _green;

    final prefetchInfo = event.isPrefetched
        ? ' [Prefetched from ${event.triggeredFromScreen}]'
        : '';
    buffer.writeln(
      '$statusColor[API INSPECTOR]$reset Screen: ${event.screenName}$prefetchInfo '
      '$dim(${event.id})$reset',
    );
    if (config.showRequest) {
      buffer.writeln('[REQUEST] ${event.method} ${event.url}');
    }

    if (config.showResponse && event.response != null) {
      final res = event.response!;
      final statusMsg =
          res.statusMessage != null && res.statusMessage!.isNotEmpty
              ? ' ${res.statusMessage}'
              : '';
      buffer.writeln(
        '$statusColor[RESPONSE]$reset Status: ${res.statusCode ?? '-'}$statusMsg',
      );
      if (config.showHeaders && res.headers.isNotEmpty) {
        buffer.writeln(
          '$dim[RESPONSE HEADERS]$reset ${JsonFormatter.compactPrint(res.headers)}',
        );
      }
      if (config.showResponseBody && res.body != null) {
        buffer.writeln(
          '[DATA] ${_previewBody(res.body, maxChars: 1500)}',
        );
      }
    }

    if (event.error != null) {
      final err = event.error!;
      buffer.writeln(
        '${c ? _red : ''}[ERROR]$reset ${err.category.label}: ${err.message}',
      );
    }

    final durationText = DurationFormatter.formatDuration(event.duration);
    final sizeText = JsonFormatter.formatBytes(event.response?.sizeBytes);
    final slowTag = isSlow ? ' [SLOW]' : '';
    buffer.writeln(
      '[PERFORMANCE] Duration: $durationText$slowTag | Size: $sizeText',
    );

    return buffer.toString().trimRight();
  }

  static String _previewBody(dynamic body, {int maxChars = 1500}) {
    final pretty = JsonFormatter.prettyPrint(body);
    if (pretty.length <= maxChars) return pretty;
    return '${pretty.substring(0, maxChars)}\n... (truncated in console, view full payload in In-App Inspector)';
  }
}
