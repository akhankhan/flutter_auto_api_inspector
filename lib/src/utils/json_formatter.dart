import 'dart:convert';

/// High-performance utilities for formatting, previewing, parsing, and
/// measuring JSON and text payloads without blocking the UI thread.
class JsonFormatter {
  const JsonFormatter._();

  static const JsonEncoder _prettyEncoder = JsonEncoder.withIndent('  ');

  /// Maximum string length we attempt to `jsonDecode` automatically.
  static const int maxAutoDecodeChars = 256 * 1024;

  /// Attempts to decode [input] if it is a reasonably sized JSON string;
  /// returns parsed `Map`/`List` when valid JSON, otherwise returns [input].
  static dynamic tryDecode(dynamic input, {int maxChars = maxAutoDecodeChars}) {
    if (input == null) return null;
    if (input is Map || input is List) return input;
    if (input is String) {
      if (input.isEmpty || input.length > maxChars) return input;
      // Fast leading/trailing character check without allocating `.trim()` on huge strings.
      var start = 0;
      var end = input.length - 1;
      while (start <= end && input.codeUnitAt(start) <= 0x20) {
        start++;
      }
      while (end >= start && input.codeUnitAt(end) <= 0x20) {
        end--;
      }
      if (end - start < 1) return input;
      final first = input.codeUnitAt(start);
      final last = input.codeUnitAt(end);
      final isObj = first == 0x7B && last == 0x7D; // { ... }
      final isArr = first == 0x5B && last == 0x5D; // [ ... ]
      if (isObj || isArr) {
        try {
          return jsonDecode(input);
        } catch (_) {
          return input;
        }
      }
    }
    return input;
  }

  /// Returns true if [value] is structured JSON (`Map`, `List`, or valid JSON string).
  static bool isJson(dynamic value) {
    if (value is Map || value is List) return true;
    final decoded = tryDecode(value);
    return decoded is Map || decoded is List;
  }

  /// Formats [value] as pretty-printed indented JSON when possible.
  /// Intended for on-demand Raw view / Copy / Export (not per-frame calls).
  static String prettyPrint(dynamic value, {int maxOutputChars = 512 * 1024}) {
    if (value == null) return '';
    if (value is String && value.length > maxAutoDecodeChars) {
      return value.length > maxOutputChars
          ? '${value.substring(0, maxOutputChars)}\n... [Preview capped at ${formatBytes(maxOutputChars)}]'
          : value;
    }
    final decoded = tryDecode(value);
    if (decoded is Map || decoded is List) {
      try {
        final formatted = _prettyEncoder.convert(_toEncodable(decoded));
        if (formatted.length > maxOutputChars) {
          return '${formatted.substring(0, maxOutputChars)}\n... [Preview capped at ${formatBytes(maxOutputChars)}]';
        }
        return formatted;
      } catch (_) {
        return decoded.toString();
      }
    }
    final text = decoded.toString();
    return text.length > maxOutputChars
        ? '${text.substring(0, maxOutputChars)}\n... [Preview capped]'
        : text;
  }

  /// Bounded O(maxChars) preview formatter for Console logs — stops walking
  /// nested Maps/Lists as soon as [maxChars] is reached!
  static String previewPrint(dynamic value, {int maxChars = 600}) {
    if (value == null) return '';
    if (value is String) {
      if (value.length <= maxChars) return value;
      return '${value.substring(0, maxChars)}... (truncated in console)';
    }
    final buffer = StringBuffer();
    _writeBoundedPreview(value, buffer, maxChars);
    if (buffer.length > maxChars) {
      return '${buffer.toString().substring(0, maxChars)}... (truncated in console)';
    }
    return buffer.toString();
  }

  static void _writeBoundedPreview(
    dynamic node,
    StringBuffer out,
    int maxChars,
  ) {
    if (out.length >= maxChars) return;
    if (node == null) {
      out.write('null');
      return;
    }
    if (node is num || node is bool) {
      out.write(node);
      return;
    }
    if (node is String) {
      out.write('"');
      final remaining = maxChars - out.length;
      if (node.length <= remaining) {
        out.write(node);
      } else if (remaining > 0) {
        out.write(node.substring(0, remaining));
      }
      out.write('"');
      return;
    }
    if (node is Map) {
      out.write('{');
      var first = true;
      for (final entry in node.entries) {
        if (out.length >= maxChars) {
          out.write(', ...');
          break;
        }
        if (!first) out.write(', ');
        first = false;
        out.write('"${entry.key}": ');
        _writeBoundedPreview(entry.value, out, maxChars);
      }
      out.write('}');
      return;
    }
    if (node is Iterable) {
      out.write('[');
      var first = true;
      for (final item in node) {
        if (out.length >= maxChars) {
          out.write(', ...');
          break;
        }
        if (!first) out.write(', ');
        first = false;
        _writeBoundedPreview(item, out, maxChars);
      }
      out.write(']');
      return;
    }
    out.write(node.toString());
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

  /// Fast O(1) / bounded byte-size estimator that avoids serializing huge Maps.
  static int? estimateByteSize(dynamic value) {
    if (value == null) return null;
    if (value is List<int>) return value.length;
    if (value is String) return value.length;
    if (value is Map || value is Iterable) {
      var estimate = 2;
      _accumulateSizeEstimate(value, (delta) => estimate += delta, budget: 800);
      return estimate;
    }
    return value.toString().length;
  }

  static int _accumulateSizeEstimate(
    dynamic node,
    void Function(int) add, {
    required int budget,
  }) {
    if (budget <= 0 || node == null) return budget;
    if (node is String) {
      add(node.length + 2);
      return budget - 1;
    }
    if (node is num || node is bool) {
      add(6);
      return budget - 1;
    }
    if (node is Map) {
      var rem = budget;
      for (final e in node.entries) {
        add(e.key.toString().length + 4);
        rem = _accumulateSizeEstimate(e.value, add, budget: rem - 1);
        if (rem <= 0) {
          // Extrapolate remaining keys cheaply when map is huge.
          add(node.length * 24);
          break;
        }
      }
      return rem;
    }
    if (node is Iterable) {
      var rem = budget;
      var visited = 0;
      var sampleStart = 0;
      add(0);
      for (final item in node) {
        visited++;
        final before = rem;
        rem = _accumulateSizeEstimate(item, (d) {
          sampleStart += d;
          add(d);
        }, budget: rem - 1);
        if (rem <= 0 && node is List && node.length > visited) {
          final avg = visited > 0 ? (sampleStart ~/ visited) : 32;
          add((node.length - visited) * avg);
          break;
        }
        if (before == rem) rem--;
      }
      return rem;
    }
    add(16);
    return budget - 1;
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
