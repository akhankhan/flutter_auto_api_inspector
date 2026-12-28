import '../core/inspector_config.dart';
import '../models/api_error.dart';
import '../models/api_event.dart';
import '../utils/duration_formatter.dart';
import '../utils/json_formatter.dart';

/// Formats [ApiEvent] records into clean, structured console log blocks using
/// O(maxChars) bounded previews so huge JSON responses never lag the app.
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
    String? precomputedBodyPreview,
  }) {
    final buffer = StringBuffer();
    final c = allowAnsi && config.useColoredConsoleLogs;
    final accent = c ? _cyan : '';
    final dim = c ? _dim : '';
    final reset = c ? _reset : '';

    final prefetchInfo = event.isPrefetched
        ? ' [Prefetched from ${event.triggeredFromScreen}]'
        : '';
    final replayTag =
        event.isReplayed ? ' [Replayed from ${event.replayedFromEventId}]' : '';
    buffer.writeln(
      '$accent[API INSPECTOR]$reset Screen: ${event.screenName}$prefetchInfo$replayTag '
      '$dim(${event.id} • ${event.request.clientType})$reset',
    );
    if (event.isGraphQl) {
      buffer.writeln('$accent[GRAPHQL]$reset ${event.graphQl!.displayTitle}');
    }
    if (event.isMocked) {
      final warn = c ? _yellow : '';
      buffer.writeln(
        '$warn[MOCK / CHAOS]$reset ${event.mockInfo!.summaryBadge} (${event.mockInfo!.ruleName})',
      );
    }
    if (event.isDuplicate) {
      final dup = event.duplicateInfo!;
      final warn = c ? _yellow : '';
      buffer.writeln(
        '$warn[DUPLICATE]$reset ${dup.badgeLabel} '
        '(+${DurationFormatter.formatDuration(dup.deltaFromPrevious)} after ${dup.previousEventId})',
      );
    }
    if (event.caller != null) {
      final caller = event.caller!;
      final loc =
          caller.ideLocation.isNotEmpty ? ' (${caller.ideLocation})' : '';
      final uiInfo = (caller.uiDisplayLabel != null &&
              caller.uiDisplayLabel != caller.displayLabel)
          ? ' | UI: ${caller.uiDisplayLabel}'
          : '';
      buffer.writeln('$dim[CALLER]$reset ${caller.displayLabel}$loc$uiInfo');
    }

    if (config.showRequest) {
      buffer.writeln('$accent[REQUEST]$reset ${event.method} ${event.url}');
      if (config.showHeaders && event.requestHeaders.isNotEmpty) {
        buffer.writeln(
          '$dim[HEADERS]$reset ${JsonFormatter.previewPrint(event.requestHeaders, maxChars: 400)}',
        );
      }
      if (config.showRequestBody && event.requestBody != null) {
        final preview = precomputedBodyPreview ??
            JsonFormatter.previewPrint(event.requestBody, maxChars: 500);
        buffer.writeln('[BODY] $preview');
      }
    }

    return buffer.toString().trimRight();
  }

  /// Formats a completed response or failed API event.
  static String formatCompletion(
    ApiEvent event,
    ApiInspectorConfig config, {
    bool allowAnsi = false,
    String? precomputedBodyPreview,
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
    final replayTag =
        event.isReplayed ? ' [Replayed from ${event.replayedFromEventId}]' : '';
    buffer.writeln(
      '$statusColor[API INSPECTOR]$reset Screen: ${event.screenName}$prefetchInfo$replayTag '
      '$dim(${event.id})$reset',
    );
    if (event.isGraphQl) {
      final gql = event.graphQl!;
      buffer.writeln('$dim[GRAPHQL]$reset ${gql.displayTitle}');
      if (gql.hasErrors) {
        buffer.writeln(
          '${c ? _yellow : ''}[GRAPHQL ERRORS]$reset ${gql.graphQlErrors.join(' | ')}',
        );
      }
    }
    if (event.isMocked) {
      final warn = c ? _yellow : '';
      buffer.writeln(
        '$warn[MOCK / CHAOS]$reset ${event.mockInfo!.summaryBadge} (${event.mockInfo!.ruleName})',
      );
    }
    if (event.isDuplicate) {
      final dup = event.duplicateInfo!;
      final warn = c ? _yellow : '';
      buffer.writeln(
        '$warn[DUPLICATE]$reset ${dup.badgeLabel} '
        '(+${DurationFormatter.formatDuration(dup.deltaFromPrevious)} after ${dup.previousEventId})',
      );
    }
    if (event.caller != null) {
      final caller = event.caller!;
      final loc =
          caller.ideLocation.isNotEmpty ? ' (${caller.ideLocation})' : '';
      final uiInfo = (caller.uiDisplayLabel != null &&
              caller.uiDisplayLabel != caller.displayLabel)
          ? ' | UI: ${caller.uiDisplayLabel}'
          : '';
      buffer.writeln('$dim[CALLER]$reset ${caller.displayLabel}$loc$uiInfo');
    }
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
          '$dim[RESPONSE HEADERS]$reset ${JsonFormatter.previewPrint(res.headers, maxChars: 400)}',
        );
      }
      if (config.showResponseBody && res.body != null) {
        final preview = precomputedBodyPreview ??
            JsonFormatter.previewPrint(res.body, maxChars: 600);
        buffer.writeln('[DATA] $preview');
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
}
