import 'dart:convert';

/// Utilities for formatting, parsing, and measuring JSON and text payloads.
class JsonFormatter {
  const JsonFormatter._();

  static const JsonEncoder _prettyEncoder = JsonEncoder.withIndent('  ');

  /// Attempts to decode [input] if it is a JSON string; returns parsed
  /// `Map`/`List` when valid JSON, otherwise returns [input] unchanged.
  static dynamic tryDecode(dynamic input) {
    if (input == null) return null;
    if (input is Map || input is List) return input;
    if (input is String) {
      final trimmed = input.trim();
      if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
          (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
        try {
          return jsonDecode(trimmed);
        } catch (_) {
          return input;
        }
      }
    }
    return input;
  }

  /// Returns true if [value] is structured JSON (`Map`, `List`, or JSON string).
  static bool isJson(dynamic value) {
    final decoded = tryDecode(value);
    return decoded is Map || decoded is List;
  }

  /// Formats [value] as pretty-printed indented JSON when possible.
  static String prettyPrint(dynamic value) {
    if (value == null) return '';
    final decoded = tryDecode(value);
    if (decoded is Map || decoded is List) {
      try {
        return _prettyEncoder.convert(_toEncodable(decoded));
      } catch (_) {
        return decoded.toString();
      }
    }
    return decoded.toString();
  }

  /// Formats [value] as compact single-line JSON when possible.
  static String compactPrint(dynamic value) {
    if (value == null) return '';
    final decoded = tryDecode(value);
    if (decoded is Map || decoded is List) {
      try {
        return jsonEncode(_toEncodable(decoded));
      } catch (_) {
        return decoded.toString();
      }
    }
    return decoded.toString();
  }

  /// Estimates UTF-8 byte length of a body payload without throwing.
  static int? estimateByteSize(dynamic value) {
    if (value == null) return null;
    if (value is List<int>) return value.length;
    if (value is String) return utf8.encode(value).length;
    try {
      return utf8.encode(jsonEncode(_toEncodable(value))).length;
    } catch (_) {
      return utf8.encode(value.toString()).length;
    }
  }

  /// Formats byte counts into human-readable labels (e.g. `420 B`, `14.2 KB`).
  static String formatBytes(int? bytes) {
    if (bytes == null) return '-';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  static dynamic _toEncodable(dynamic value) {
    if (value == null || value is num || value is bool || value is String) {
      return value;
    }
    if (value is Map) {
      return value.map(
        (key, val) => MapEntry(key.toString(), _toEncodable(val)),
      );
    }
    if (value is Iterable) {
      return value.map(_toEncodable).toList(growable: false);
    }
    return value.toString();
  }
}
