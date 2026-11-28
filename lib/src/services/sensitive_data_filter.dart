import 'dart:convert';

import '../core/inspector_config.dart';
import '../utils/json_formatter.dart';

/// Output of sanitizing and bounding an HTTP request or response payload.
class BodySanitizationResult {
  const BodySanitizationResult({
    required this.body,
    required this.sizeBytes,
    required this.isTruncated,
  });

  final dynamic body;
  final int? sizeBytes;
  final bool isTruncated;
}

/// High-speed, zero-jank filter that masks sensitive headers, query parameters,
/// URLs, and nested JSON payloads while strictly bounding payload sizes and
/// collection item counts so large API responses never block the UI thread.
class SensitiveDataFilter {
  SensitiveDataFilter(ApiInspectorConfig config)
      : _sensitiveHeaders = config.sensitiveHeaders
            .map((e) => e.trim().toLowerCase())
            .where((e) => e.isNotEmpty)
            .toSet(),
        _sensitiveKeys = config.sensitiveKeys
            .map(_normalizeKey)
            .where((e) => e.isNotEmpty)
            .toSet(),
        _maskPlaceholder = config.maskPlaceholder,
        _maxBodyBytes = config.maxBodyBytes,
        _maxCollectionItems = config.maxCollectionItems {
    _longSensitiveKeys =
        _sensitiveKeys.where((k) => k.length >= 4).toList(growable: false);

    if (_sensitiveKeys.isNotEmpty) {
      final alternation = config.sensitiveKeys
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .map(RegExp.escape)
          .join('|');
      _combinedJsonMaskRegex = RegExp(
        '("(?:$alternation)"\\s*:\\s*)"[^"]*"',
        caseSensitive: false,
      );
      _combinedFormMaskRegex = RegExp(
        '(\\b(?:$alternation)=)([^&\\s]+)',
        caseSensitive: false,
      );
    }
  }

  static final RegExp _separatorRegex = RegExp(r'[-_\s]');

  final Set<String> _sensitiveHeaders;
  final Set<String> _sensitiveKeys;
  late final List<String> _longSensitiveKeys;
  final String _maskPlaceholder;
  final int _maxBodyBytes;
  final int _maxCollectionItems;

  RegExp? _combinedJsonMaskRegex;
  RegExp? _combinedFormMaskRegex;

  static String _normalizeKey(String key) {
    final lower = key.trim().toLowerCase();
    if (!lower.contains('_') && !lower.contains('-') && !lower.contains(' ')) {
      return lower;
    }
    return lower.replaceAll(_separatorRegex, '');
  }

  bool isSensitiveHeader(String headerName) {
    return _sensitiveHeaders.contains(headerName.trim().toLowerCase());
  }

  bool isSensitiveKey(String keyName) {
    final normalized = _normalizeKey(keyName);
    if (_sensitiveKeys.contains(normalized)) return true;
    for (var i = 0; i < _longSensitiveKeys.length; i++) {
      if (normalized.contains(_longSensitiveKeys[i])) {
        return true;
      }
    }
    return false;
  }

  /// Returns a masked copy of [headers].
  Map<String, dynamic> maskHeaders(Map<dynamic, dynamic>? headers) {
    if (headers == null || headers.isEmpty) {
      return const <String, dynamic>{};
    }
    final result = <String, dynamic>{};
    headers.forEach((rawKey, value) {
      final key = rawKey.toString();
      if (isSensitiveHeader(key)) {
        result[key] = _maskPlaceholder;
      } else if (value is List) {
        result[key] = value.length == 1
            ? value.first.toString()
            : value.map((e) => e.toString()).toList(growable: false);
      } else {
        result[key] = value;
      }
    });
    return result;
  }

  /// Returns a masked copy of [queryParameters].
  Map<String, dynamic> maskQueryParameters(Map<dynamic, dynamic>? query) {
    if (query == null || query.isEmpty) {
      return const <String, dynamic>{};
    }
    final result = <String, dynamic>{};
    query.forEach((rawKey, value) {
      final key = rawKey.toString();
      if (isSensitiveKey(key)) {
        result[key] = _maskPlaceholder;
      } else {
        result[key] = value;
      }
    });
    return result;
  }

  /// Masks any sensitive query parameters embedded inside [url].
  String maskUrl(String url) {
    if (!url.contains('?')) return url;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.queryParametersAll.isEmpty) {
      return url;
    }
    var changed = false;
    final maskedParams = <String, List<String>>{};
    uri.queryParametersAll.forEach((key, values) {
      if (isSensitiveKey(key)) {
        changed = true;
        maskedParams[key] =
            List<String>.filled(values.length, _maskPlaceholder);
      } else {
        maskedParams[key] = values;
      }
    });
    if (!changed) return url;
    return uri.replace(queryParameters: maskedParams).toString();
  }

  /// Masks sensitive keys recursively across Maps, Lists, and JSON strings,
  /// truncating oversized bodies BEFORE running regex or deep-cloning.
  BodySanitizationResult sanitizeBody(dynamic rawBody, {int? knownSizeBytes}) {
    if (rawBody == null) {
      return BodySanitizationResult(
        body: null,
        sizeBytes: knownSizeBytes,
        isTruncated: false,
      );
    }

    if (rawBody is List<int>) {
      final size = knownSizeBytes ?? rawBody.length;
      if (size > _maxBodyBytes) {
        return BodySanitizationResult(
          body: '<Binary/large payload truncated: '
              '${JsonFormatter.formatBytes(size)} '
              '(limit: ${JsonFormatter.formatBytes(_maxBodyBytes)})>',
          sizeBytes: size,
          isTruncated: true,
        );
      }
      try {
        final decodedText = utf8.decode(rawBody, allowMalformed: false);
        return sanitizeBody(decodedText, knownSizeBytes: size);
      } catch (_) {
        return BodySanitizationResult(
          body: '<Binary payload: ${JsonFormatter.formatBytes(size)}>',
          sizeBytes: size,
          isTruncated: false,
        );
      }
    }

    // Fast path for oversized raw strings: slice FIRST, then mask ONLY the tiny preview!
    if (rawBody is String) {
      final size = knownSizeBytes ?? rawBody.length;
      if (size > _maxBodyBytes || rawBody.length > _maxBodyBytes) {
        final previewLimit = _maxBodyBytes < 4096 ? _maxBodyBytes : 4096;
        final slice = rawBody.length > previewLimit
            ? rawBody.substring(0, previewLimit)
            : rawBody;
        final maskedPreview = _maskRawTextFallback(slice);
        return BodySanitizationResult(
          body: '$maskedPreview\n\n... [TRUNCATED: captured preview of '
              '${JsonFormatter.formatBytes(size)}, '
              'limit ${JsonFormatter.formatBytes(_maxBodyBytes)}]',
          sizeBytes: size,
          isTruncated: true,
        );
      }

      final decoded = JsonFormatter.tryDecode(rawBody, maxChars: _maxBodyBytes);
      if (decoded is Map || decoded is List) {
        final budget = _TraversalBudget(maxNodes: 4000);
        final masked = _maskBounded(decoded, budget, depth: 0);
        return BodySanitizationResult(
          body: masked,
          sizeBytes: size,
          isTruncated: budget.wasTruncated,
        );
      }

      return BodySanitizationResult(
        body: _maskRawTextFallback(rawBody),
        sizeBytes: size,
        isTruncated: false,
      );
    }

    // Already-decoded Map / List (e.g. from Dio)
    if (rawBody is Map || rawBody is Iterable) {
      final estimatedSize =
          knownSizeBytes ?? JsonFormatter.estimateByteSize(rawBody);
      if (estimatedSize != null && estimatedSize > _maxBodyBytes) {
        final preview = JsonFormatter.previewPrint(
          _maskBounded(rawBody, _TraversalBudget(maxNodes: 150), depth: 0),
          maxChars: _maxBodyBytes < 4096 ? _maxBodyBytes : 4096,
        );
        return BodySanitizationResult(
          body: '$preview\n\n... [TRUNCATED: captured preview of '
              '${JsonFormatter.formatBytes(estimatedSize)}, '
              'limit ${JsonFormatter.formatBytes(_maxBodyBytes)}]',
          sizeBytes: estimatedSize,
          isTruncated: true,
        );
      }

      final budget = _TraversalBudget(maxNodes: 4000);
      final masked = _maskBounded(rawBody, budget, depth: 0);
      return BodySanitizationResult(
        body: masked,
        sizeBytes: estimatedSize,
        isTruncated: budget.wasTruncated,
      );
    }

    final text = rawBody.toString();
    return BodySanitizationResult(
      body: text,
      sizeBytes: knownSizeBytes ?? text.length,
      isTruncated: false,
    );
  }

  /// Recursively masks sensitive keys with strict node and collection caps.
  dynamic maskDynamic(dynamic value) {
    return _maskBounded(value, _TraversalBudget(maxNodes: 10000), depth: 0);
  }

  dynamic _maskBounded(dynamic value, _TraversalBudget budget,
      {required int depth}) {
    if (value == null || value is num || value is bool) {
      return value;
    }
    if (depth > 16 || budget.remaining <= 0) {
      budget.wasTruncated = true;
      return '<Truncated nested data>';
    }

    if (value is String) {
      // Only attempt nested JSON decode if the string starts with `{` or `[`.
      if (value.length > 2 && value.length <= 32768) {
        final c0 = value.codeUnitAt(0);
        if (c0 == 0x7B || c0 == 0x5B) {
          final decoded = JsonFormatter.tryDecode(value, maxChars: 32768);
          if (decoded is Map || decoded is List) {
            return _maskBounded(decoded, budget, depth: depth + 1);
          }
        }
      }
      if (value.length > 8192) {
        budget.wasTruncated = true;
        return '${value.substring(0, 8192)}... [string truncated]';
      }
      return value;
    }

    if (value is Map) {
      final result = <String, dynamic>{};
      var count = 0;
      for (final entry in value.entries) {
        if (count >= _maxCollectionItems || budget.remaining <= 0) {
          final omitted = value.length - count;
          if (omitted > 0) {
            result['__truncated__'] =
                '+$omitted more keys omitted for performance';
            budget.wasTruncated = true;
          }
          break;
        }
        count++;
        budget.remaining--;
        final key = entry.key.toString();
        final entryValue = entry.value;
        if (isSensitiveKey(key) || isSensitiveHeader(key)) {
          if (entryValue is Map) {
            result[key] = _maskBounded(entryValue, budget, depth: depth + 1);
          } else if (entryValue is Iterable) {
            result[key] = entryValue
                .take(_maxCollectionItems)
                .map(
                  (item) => (item is Map || item is Iterable)
                      ? _maskBounded(item, budget, depth: depth + 1)
                      : _maskPlaceholder,
                )
                .toList(growable: false);
          } else {
            result[key] = _maskPlaceholder;
          }
        } else {
          result[key] = _maskBounded(entryValue, budget, depth: depth + 1);
        }
      }
      return result;
    }

    if (value is Iterable) {
      final list = <dynamic>[];
      var count = 0;
      final total = value is List ? value.length : null;
      for (final item in value) {
        if (count >= _maxCollectionItems || budget.remaining <= 0) {
          final omitted = total != null ? (total - count) : null;
          list.add(
            omitted != null
                ? '... (+$omitted more items omitted for performance)'
                : '... (more items omitted for performance)',
          );
          budget.wasTruncated = true;
          break;
        }
        count++;
        budget.remaining--;
        list.add(_maskBounded(item, budget, depth: depth + 1));
      }
      return list;
    }

    return value.toString();
  }

  /// Ensures exported JSON objects have all sensitive keys/headers masked.
  Map<String, dynamic> maskExportPayload(Map<String, dynamic> payload) {
    final masked = _maskBounded(
      payload,
      _TraversalBudget(maxNodes: 50000),
      depth: 0,
    );
    return masked is Map<String, dynamic> ? masked : payload;
  }

  String _maskRawTextFallback(String input) {
    if (input.isEmpty || _sensitiveKeys.isEmpty) return input;
    var output = input;
    final jsonRx = _combinedJsonMaskRegex;
    if (jsonRx != null) {
      output = output.replaceAllMapped(
        jsonRx,
        (m) => '${m.group(1)}"$_maskPlaceholder"',
      );
    }
    final formRx = _combinedFormMaskRegex;
    if (formRx != null) {
      output = output.replaceAllMapped(
        formRx,
        (m) => '${m.group(1)}$_maskPlaceholder',
      );
    }
    return output;
  }
}

class _TraversalBudget {
  _TraversalBudget({required this.maxNodes}) : remaining = maxNodes;

  final int maxNodes;
  int remaining;
  bool wasTruncated = false;
}
