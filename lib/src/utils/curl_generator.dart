import '../models/api_event.dart';
import 'json_formatter.dart';

/// Generates reproducible, masked cURL commands from an [ApiEvent].
class CurlGenerator {
  const CurlGenerator._();

  static String generate(ApiEvent event) {
    final req = event.request;
    final parts = <String>[
      'curl -X ${req.method}',
      "'${_escapeSingleQuotes(req.url)}'",
    ];

    req.headers.forEach((key, value) {
      if (key.toLowerCase() == 'content-length') return;
      final headerValue = value is Iterable ? value.join(', ') : '$value';
      parts.add("-H '${_escapeSingleQuotes('$key: $headerValue')}'");
    });

    if (req.isMultipart) {
      if (req.body is Map) {
        (req.body as Map).forEach((key, value) {
          if (key == '_files') return;
          parts.add("-F '${_escapeSingleQuotes('$key=$value')}'");
        });
      }
      for (final file in req.files) {
        final name = file.filename ?? 'file';
        parts.add("-F '${_escapeSingleQuotes('${file.fieldName}=@$name')}'");
      }
    } else if (req.body != null) {
      final serialized = req.body is String
          ? req.body as String
          : JsonFormatter.compactPrint(req.body);
      if (serialized.isNotEmpty) {
        parts.add("-d '${_escapeSingleQuotes(serialized)}'");
      }
    }

    return parts.join(' \\\n  ');
  }

  static String _escapeSingleQuotes(String value) {
    return value.replaceAll("'", r"'\''");
  }
}
