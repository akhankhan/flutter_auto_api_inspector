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

/// Masks sensitive headers, query parameters, URLs, and nested JSON payloads,
/// and enforces the configured maximum body capture size.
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
        _maxBodyBytes = config.maxBodyBytes;

  final Set<String> _sensitiveHeaders;
  final Set<String> _sensitiveKeys;
  final String _maskPlaceholder;
  final int _maxBodyBytes;

  static String _normalizeKey(String key) =>
      key.trim().toLowerCase().replaceAll(RegExp(r'[-_\s]'), '');

  bool isSensitiveHeader(String headerName) {
    return _sensitiveHeaders.contains(headerName.trim().toLowerCase());
  }

  bool isSensitiveKey(String keyName) {
    final normalized = _normalizeKey(keyName);
    if (_sensitiveKeys.contains(normalized)) return true;
    // Also catch common composite keys like `user_password` or `authToken`.
    for (final sensitive in _sensitiveKeys) {
      if (sensitive.length >= 4 && normalized.contains(sensitive)) {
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
  /// and truncates bodies exceeding [ApiInspectorConfig.maxBodyBytes].
  BodySanitizationResult sanitizeBody(dynamic rawBody, {int? knownSizeBytes}) {
    if (rawBody == null) {
      return BodySanitizationResult(
        body: null,
        sizeBytes: knownSizeBytes,
        isTruncated: false,
      );
    }

    // Handle raw binary payloads safely without bloating memory.
    if (rawBody is List<int>) {
      final size = knownSizeBytes ?? rawBody.length;
      if (size > _maxBodyBytes) {
        return BodySanitizationResult(
          body: '<Binary payload truncated: ${JsonFormatter.formatBytes(size)} '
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

    final estimatedSize =
        knownSizeBytes ?? JsonFormatter.estimateByteSize(rawBody);

    // If payload exceeds maxBodyBytes, mask preview text and mark truncated.
    if (estimatedSize != null && estimatedSize > _maxBodyBytes) {
      final previewLimit = _maxBodyBytes < 4096 ? _maxBodyBytes : 4096;
      final rawText = rawBody is String
          ? rawBody
          : JsonFormatter.compactPrint(maskDynamic(rawBody));
      final maskedText = _maskRawTextFallback(rawText);
      final preview = maskedText.length > previewLimit
          ? maskedText.substring(0, previewLimit)
          : maskedText;
      return BodySanitizationResult(
        body: '$preview\n\n... [TRUNCATED: captured preview of '
            '${JsonFormatter.formatBytes(estimatedSize)}, '
            'limit ${JsonFormatter.formatBytes(_maxBodyBytes)}]',
        sizeBytes: estimatedSize,
        isTruncated: true,
      );
    }

    final decoded = JsonFormatter.tryDecode(rawBody);
    if (decoded is Map || decoded is List) {
      final masked = maskDynamic(decoded);
      return BodySanitizationResult(
        body: masked,
        sizeBytes: estimatedSize,
        isTruncated: false,
      );
    }

    if (decoded is String) {
      return BodySanitizationResult(
        body: _maskRawTextFallback(decoded),
        sizeBytes: estimatedSize,
        isTruncated: false,
      );
    }

    return BodySanitizationResult(
      body: decoded.toString(),
      sizeBytes: estimatedSize,
      isTruncated: false,
    );
  }

  /// Recursively masks sensitive keys in arbitrary nested Dart Maps/Lists.
  dynamic maskDynamic(dynamic value) {
    if (value == null || value is num || value is bool) {
      return value;
    }
    if (value is String) {
      final decoded = JsonFormatter.tryDecode(value);
      if (decoded is Map || decoded is List) {
        return maskDynamic(decoded);
      }
      return value;
    }
    if (value is Map) {
      final result = <String, dynamic>{};
      value.forEach((rawKey, entryValue) {
        final key = rawKey.toString();
        if (isSensitiveKey(key) || isSensitiveHeader(key)) {
          if (entryValue is Map) {
            result[key] = maskDynamic(entryValue);
          } else if (entryValue is Iterable) {
            result[key] = entryValue
                .map(
                  (item) => (item is Map || item is Iterable)
                      ? maskDynamic(item)
                      : _maskPlaceholder,
                )
                .toList(growable: false);
          } else {
            result[key] = _maskPlaceholder;
          }
        } else {
          result[key] = maskDynamic(entryValue);
        }
      });
      return result;
    }
    if (value is Iterable) {
      return value.map(maskDynamic).toList(growable: false);
    }
    return value.toString();
  }

  /// Ensures exported JSON objects have all sensitive keys/headers masked.
  Map<String, dynamic> maskExportPayload(Map<String, dynamic> payload) {
    final masked = maskDynamic(payload);
    return masked is Map<String, dynamic> ? masked : payload;
  }

  /// Masks `key=value` or `"key":"value"` patterns inside truncated/plain text.
  String _maskRawTextFallback(String input) {
    if (input.isEmpty || _sensitiveKeys.isEmpty) return input;
    var output = input;
    for (final key in _sensitiveKeys) {
      final jsonPattern = RegExp(
        '("$key"\\s*:\\s*)"[^"]*"',
        caseSensitive: false,
      );
      output = output.replaceAllMapped(
        jsonPattern,
        (m) => '${m.group(1)}"$_maskPlaceholder"',
      );
      final formPattern = RegExp(
        '(\\b$key=)([^&\\s]+)',
        caseSensitive: false,
      );
      output = output.replaceAllMapped(
        formPattern,
        (m) => '${m.group(1)}$_maskPlaceholder',
      );
    }
    return output;
  }
}
