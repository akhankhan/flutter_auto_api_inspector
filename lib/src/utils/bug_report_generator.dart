import '../models/api_error.dart';
import '../models/api_event.dart';
import 'duration_formatter.dart';
import 'json_formatter.dart';
import 'platform_utils.dart';

/// Generates a clean, sensitive-data-masked QA Bug Report ready to paste into
/// Slack, Jira, GitHub Issues, Linear, or WhatsApp in 1 tap.
class BugReportGenerator {
  const BugReportGenerator._();

  /// Builds a concise, human-readable Markdown QA Bug Report for [event].
  ///
  /// All headers, URLs, query parameters, and request/response bodies inside
  /// [event] are already recursively masked by `SensitiveDataFilter`.
  static String generate(ApiEvent event) {
    final buffer = StringBuffer();
    final statusStr = event.isPending
        ? 'PENDING'
        : event.isCancelled
            ? 'CANCELLED'
            : '${event.statusCode ?? 'ERROR'}'
                '${event.response?.statusMessage != null && event.response!.statusMessage!.isNotEmpty ? ' ${event.response!.statusMessage}' : ''}';

    buffer.writeln('### API Issue Report');
    buffer.writeln();
    buffer.writeln(
      '- **Endpoint:** `${event.method} ${event.displayTitle}`',
    );
    buffer.writeln('- **URL:** `${event.url}`');
    buffer.writeln('- **Status:** `$statusStr`');
    if (event.error != null) {
      buffer.writeln(
        '- **Error:** `${event.error!.category.label}` — ${event.error!.message}',
      );
    }
    if (event.isGraphQl && event.graphQl!.hasErrors) {
      buffer.writeln(
        '- **GraphQL Errors:** ${event.graphQl!.graphQlErrors.join(' | ')}',
      );
    }
    buffer.writeln(
      '- **Screen:** `${event.screenName}`'
      '${event.isPrefetched ? ' *(Prefetched from `${event.triggeredFromScreen}`)*' : ''}',
    );
    if (event.caller != null) {
      final caller = event.caller!;
      final loc =
          caller.ideLocation.isNotEmpty ? ' (`${caller.ideLocation}`)' : '';
      buffer.writeln('- **Caller:** `${caller.displayLabel}`$loc');
      if (caller.uiDisplayLabel != null &&
          caller.uiDisplayLabel != caller.displayLabel) {
        buffer.writeln('- **UI Trigger:** `${caller.uiDisplayLabel}`');
      }
    }
    if (event.isDuplicate) {
      final dup = event.duplicateInfo!;
      buffer.writeln(
        '- **Duplicate Alert:** `${dup.badgeLabel}` '
        '(+${DurationFormatter.formatDuration(dup.deltaFromPrevious)} after `${dup.previousEventId}`)',
      );
    }
    if (event.isMocked) {
      buffer.writeln(
        '- **Mock / Chaos Rule:** `${event.mockInfo!.summaryBadge}` (${event.mockInfo!.ruleName})',
      );
    }
    buffer.writeln(
      '- **Duration / Size:** `${DurationFormatter.formatDuration(event.duration)}` • '
      '`${JsonFormatter.formatBytes(event.response?.sizeBytes)}`',
    );
    buffer.writeln(
      '- **Timestamp / Platform:** `${event.timestamp.toIso8601String()}` • `${PlatformUtils.platformLabel}` (`${event.request.clientType}`)',
    );

    if (event.requestBody != null) {
      buffer.writeln();
      buffer.writeln('**Request Body (masked):**');
      buffer.writeln('```json');
      buffer.writeln(
        JsonFormatter.previewPrint(event.requestBody, maxChars: 1200),
      );
      buffer.writeln('```');
    }

    if (event.responseBody != null) {
      buffer.writeln();
      buffer.writeln('**Response Body (masked):**');
      buffer.writeln('```json');
      buffer.writeln(
        JsonFormatter.previewPrint(event.responseBody, maxChars: 1500),
      );
      buffer.writeln('```');
    }

    buffer.writeln();
    buffer.writeln('**Reproducible cURL (masked):**');
    buffer.writeln('```bash');
    buffer.writeln(event.toCurl());
    buffer.writeln('```');

    return buffer.toString().trimRight();
  }
}
