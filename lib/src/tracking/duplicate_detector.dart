import 'dart:convert';

import '../models/api_event.dart';
import '../models/duplicate_info.dart';

/// Lightweight, deterministic detector for accidental duplicate / redundant
/// API calls fired within a short sliding window (e.g. duplicate `build()`
/// triggers, double-taps, or redundant listeners).
class DuplicateDetector {
  const DuplicateDetector._();

  static const int _maxCanonicalBodyChars = 4096;

  /// Computes a canonical fingerprint for an HTTP request so semantically
  /// identical calls match even when query parameters or JSON body keys appear
  /// in different orders.
  static String buildSignature({
    required String method,
    required String url,
    Map<String, dynamic> queryParameters = const <String, dynamic>{},
    dynamic body,
  }) {
    final normalizedMethod = method.trim().toUpperCase();
    final normalizedUrl = _normalizeUrl(url, queryParameters);
    final bodySig = _canonicalizeBody(body);

    if (bodySig.isEmpty) {
      return '$normalizedMethod $normalizedUrl';
    }
    return '$normalizedMethod $normalizedUrl#$bodySig';
  }

  /// Checks [recentEvents] (ordered newest-first) for identical non-replayed
  /// requests started within [window] before [startedAt].
  ///
  /// Returns `null` when this is the first occurrence inside [window].
  static DuplicateInfo? detect({
    required String signature,
    required DateTime startedAt,
    required List<ApiEvent> recentEvents,
    required Duration window,
  }) {
    if (window <= Duration.zero || recentEvents.isEmpty) {
      return null;
    }

    final matches = <ApiEvent>[];

    for (final other in recentEvents) {
      final delta = startedAt.difference(other.timestamp);
      if (delta > window) {
        // `recentEvents` is ordered newest-first; once older than the sliding
        // window, earlier events cannot match either.
        break;
      }
      if (delta.isNegative) {
        continue;
      }
      // Explicit inspector replays are intentional and should not trigger
      // accidental duplicate-call bug warnings.
      if (other.isReplayed) {
        continue;
      }

      final otherSig = other.duplicateSignature ??
          buildSignature(
            method: other.method,
            url: other.url,
            queryParameters: other.queryParameters,
            body: other.requestBody,
          );
      if (otherSig == signature) {
        matches.add(other);
      }
    }

    if (matches.isEmpty) {
      return null;
    }

    final previous = matches.first;
    final oldestInWindow = matches.last;
    final rootEventId =
        oldestInWindow.duplicateInfo?.firstEventId ?? oldestInWindow.id;
    final deltaFromPrevious = startedAt.difference(previous.timestamp);

    return DuplicateInfo(
      signature: signature,
      occurrenceCount: matches.length + 1,
      firstEventId: rootEventId,
      previousEventId: previous.id,
      deltaFromPrevious:
          deltaFromPrevious.isNegative ? Duration.zero : deltaFromPrevious,
      window: window,
    );
  }

  static String _normalizeUrl(
    String rawUrl,
    Map<String, dynamic> extraQuery,
  ) {
    final trimmed = rawUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null) {
      return trimmed;
    }

    final merged = <String, List<String>>{};
    uri.queryParametersAll.forEach((key, values) {
      merged[key] = List<String>.from(values);
    });
    extraQuery.forEach((key, value) {
      if (value == null) return;
      if (value is Iterable) {
        merged[key] = value.map((e) => '$e').toList(growable: false);
      } else {
        merged[key] = <String>['$value'];
      }
    });

    final sortedKeys = merged.keys.toList()..sort();
    final queryBuffer = StringBuffer();
    for (var i = 0; i < sortedKeys.length; i++) {
      final k = sortedKeys[i];
      final vals = merged[k]!;
      for (var j = 0; j < vals.length; j++) {
        if (queryBuffer.isNotEmpty) queryBuffer.write('&');
        queryBuffer
          ..write(Uri.encodeQueryComponent(k))
          ..write('=')
          ..write(Uri.encodeQueryComponent(vals[j]));
      }
    }

    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final includePort = uri.hasPort &&
        !((scheme == 'http' && uri.port == 80) ||
            (scheme == 'https' && uri.port == 443));
    final authority = host.isEmpty
        ? ''
        : '$scheme://$host${includePort ? ':${uri.port}' : ''}';

    var path = uri.path;
    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }

    final queryStr = queryBuffer.toString();
    return queryStr.isEmpty ? '$authority$path' : '$authority$path?$queryStr';
  }

  static String _canonicalizeBody(dynamic body) {
    if (body == null) return '';

    dynamic normalized = body;
    if (body is String) {
      final trimmed = body.trim();
      if (trimmed.isEmpty) return '';
      if (trimmed.length <= _maxCanonicalBodyChars &&
          (trimmed.startsWith('{') || trimmed.startsWith('['))) {
        try {
          normalized = jsonDecode(trimmed);
        } catch (_) {
          return _truncate(trimmed);
        }
      } else {
        return _truncate(trimmed);
      }
    }

    try {
      final canonical = _sortDynamic(normalized, depth: 0);
      return _truncate(jsonEncode(canonical));
    } catch (_) {
      return _truncate('$normalized');
    }
  }

  static dynamic _sortDynamic(dynamic value, {required int depth}) {
    if (depth > 8 || value == null || value is num || value is bool) {
      return value;
    }
    if (value is String) {
      return value.length > 512 ? value.substring(0, 512) : value;
    }
    if (value is Map) {
      final keys = value.keys.map((k) => k.toString()).toList()..sort();
      final sorted = <String, dynamic>{};
      for (final k in keys) {
        final rawVal = value.containsKey(k) ? value[k] : null;
        sorted[k] = _sortDynamic(rawVal, depth: depth + 1);
      }
      return sorted;
    }
    if (value is Iterable) {
      return value
          .take(50)
          .map((e) => _sortDynamic(e, depth: depth + 1))
          .toList(growable: false);
    }
    return value.toString();
  }

  static String _truncate(String input) {
    if (input.length <= _maxCanonicalBodyChars) return input;
    return '${input.substring(0, _maxCanonicalBodyChars)}#${input.length}';
  }
}
