import 'dart:convert';

import '../models/api_event.dart';
import 'json_formatter.dart';

/// Exports captured [ApiEvent] history into standard **HAR 1.2** (HTTP Archive)
/// JSON format — directly importable into Chrome DevTools, Firefox DevTools,
/// Postman, Insomnia, and Charles Proxy.
///
/// All values are read from already-masked [ApiEvent] records so secrets
/// (`Authorization`, `Cookie`, `password`, `token`, etc.) are never exposed.
class HarExporter {
  const HarExporter._();

  /// Builds a HAR 1.2 JSON map for [events] (chronological order).
  static Map<String, dynamic> buildHarMap(
    List<ApiEvent> events, {
    String creatorName = 'flutter_auto_api_inspector',
    String creatorVersion = '1.5.0',
  }) {
    // Export entries in chronological (oldest-first) order per HAR 1.2 convention.
    final chronological = events.reversed.toList(growable: false);

    return <String, dynamic>{
      'log': <String, dynamic>{
        'version': '1.2',
        'creator': <String, dynamic>{
          'name': creatorName,
          'version': creatorVersion,
        },
        'entries': chronological.map(_eventToEntry).toList(growable: false),
      },
    };
  }

  /// Serializes [events] as pretty-printed HAR 1.2 JSON text.
  static String exportAsJson(
    List<ApiEvent> events, {
    String creatorName = 'flutter_auto_api_inspector',
    String creatorVersion = '1.5.0',
  }) {
    final map = buildHarMap(
      events,
      creatorName: creatorName,
      creatorVersion: creatorVersion,
    );
    return const JsonEncoder.withIndent('  ').convert(map);
  }

  static Map<String, dynamic> _eventToEntry(ApiEvent event) {
    final durationMs = event.duration?.inMilliseconds ?? 0;
    final reqBodyText = _stringifyBody(event.requestBody);
    final resBodyText = _stringifyBody(event.responseBody);
    final reqMime = event.request.contentType ?? 'application/json';
    final resMime = event.response?.contentType ?? 'application/json';

    final commentParts = <String>[
      'Screen: ${event.screenName}',
      if (event.caller != null) 'Caller: ${event.caller!.displayLabel}',
      if (event.isGraphQl) 'GraphQL: ${event.graphQl!.displayTitle}',
      if (event.isDuplicate) 'Duplicate: ${event.duplicateInfo!.badgeLabel}',
      if (event.isMocked) 'Mock: ${event.mockInfo!.summaryBadge}',
    ];

    return <String, dynamic>{
      'startedDateTime': event.timestamp.toUtc().toIso8601String(),
      'time': durationMs,
      'request': <String, dynamic>{
        'method': event.method,
        'url': event.url,
        'httpVersion': 'HTTP/1.1',
        'cookies': const <dynamic>[],
        'headers': _toNameValuePairs(event.requestHeaders),
        'queryString': _toNameValuePairs(event.queryParameters),
        if (reqBodyText != null)
          'postData': <String, dynamic>{
            'mimeType': reqMime,
            'text': reqBodyText,
          },
        'headersSize': -1,
        'bodySize': event.request.sizeBytes ?? (reqBodyText?.length ?? 0),
      },
      'response': <String, dynamic>{
        'status': event.statusCode ?? 0,
        'statusText':
            event.response?.statusMessage ?? (event.error?.message ?? ''),
        'httpVersion': 'HTTP/1.1',
        'cookies': const <dynamic>[],
        'headers': _toNameValuePairs(event.responseHeaders),
        'content': <String, dynamic>{
          'size': event.response?.sizeBytes ?? (resBodyText?.length ?? 0),
          'mimeType': resMime,
          if (resBodyText != null) 'text': resBodyText,
        },
        'redirectURL': '',
        'headersSize': -1,
        'bodySize': event.response?.sizeBytes ?? (resBodyText?.length ?? 0),
      },
      'cache': const <String, dynamic>{},
      'timings': <String, dynamic>{
        'send': 0,
        'wait': durationMs,
        'receive': 0,
      },
      if (commentParts.isNotEmpty) 'comment': commentParts.join(' | '),
    };
  }

  static List<Map<String, String>> _toNameValuePairs(
    Map<String, dynamic> map,
  ) {
    final pairs = <Map<String, String>>[];
    map.forEach((key, value) {
      if (value is List) {
        for (final item in value) {
          pairs.add(<String, String>{'name': key, 'value': '$item'});
        }
      } else {
        pairs.add(<String, String>{'name': key, 'value': '${value ?? ''}'});
      }
    });
    return pairs;
  }

  static String? _stringifyBody(dynamic body) {
    if (body == null) return null;
    if (body is String) return body;
    if (body is Map || body is List) {
      return JsonFormatter.prettyPrint(body);
    }
    return '$body';
  }
}
