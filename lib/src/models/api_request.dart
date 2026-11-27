import 'package:flutter/foundation.dart';

/// Metadata describing an uploaded file inside a multipart HTTP request.
@immutable
class MultipartFileMetadata {
  const MultipartFileMetadata({
    required this.fieldName,
    this.filename,
    this.contentType,
    this.length,
  });

  /// Form field name used to upload the file.
  final String fieldName;

  /// Original file name if available.
  final String? filename;

  /// MIME content type if declared.
  final String? contentType;

  /// Size in bytes if known.
  final int? length;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'fieldName': fieldName,
        if (filename != null) 'filename': filename,
        if (contentType != null) 'contentType': contentType,
        if (length != null) 'length': length,
      };
}

/// Captured details of an outgoing HTTP request.
@immutable
class ApiRequestData {
  const ApiRequestData({
    required this.url,
    required this.method,
    required this.timestamp,
    this.uri,
    this.headers = const <String, dynamic>{},
    this.queryParameters = const <String, dynamic>{},
    this.body,
    this.contentType,
    this.sizeBytes,
    this.isMultipart = false,
    this.files = const <MultipartFileMetadata>[],
    this.isTruncated = false,
    this.clientType = 'unknown',
  });

  /// Complete request URL (including query string if present).
  final String url;

  /// Uppercase HTTP method (GET, POST, PUT, DELETE, PATCH, etc.).
  final String method;

  /// Parsed URI when valid.
  final Uri? uri;

  /// Captured request headers (sensitive values already masked).
  final Map<String, dynamic> headers;

  /// Query parameters parsed from the URL or client options.
  final Map<String, dynamic> queryParameters;

  /// Captured request payload (Map, List, String, or metadata map).
  final dynamic body;

  /// Request Content-Type header value if available.
  final String? contentType;

  /// Approximate request payload size in bytes.
  final int? sizeBytes;

  /// Whether this request uses `multipart/form-data`.
  final bool isMultipart;

  /// File upload metadata for multipart requests.
  final List<MultipartFileMetadata> files;

  /// Whether the captured body was truncated to stay within size limits.
  final bool isTruncated;

  /// Origin HTTP adapter (`dio`, `http`, `dart:io`, or `custom`).
  final String clientType;

  /// Timestamp when the request started.
  final DateTime timestamp;

  /// Path portion of the URI (e.g. `/api/products`), or raw [url] fallback.
  String get path {
    final parsed = uri ?? Uri.tryParse(url);
    if (parsed == null || parsed.path.isEmpty) {
      return url;
    }
    return parsed.path;
  }

  /// Host portion of the URI (e.g. `api.example.com`).
  String get host {
    final parsed = uri ?? Uri.tryParse(url);
    return parsed?.host ?? '';
  }

  ApiRequestData copyWith({
    String? url,
    String? method,
    Uri? uri,
    Map<String, dynamic>? headers,
    Map<String, dynamic>? queryParameters,
    dynamic body,
    String? contentType,
    int? sizeBytes,
    bool? isMultipart,
    List<MultipartFileMetadata>? files,
    bool? isTruncated,
    String? clientType,
    DateTime? timestamp,
  }) {
    return ApiRequestData(
      url: url ?? this.url,
      method: method ?? this.method,
      uri: uri ?? this.uri,
      headers: headers ?? this.headers,
      queryParameters: queryParameters ?? this.queryParameters,
      body: body ?? this.body,
      contentType: contentType ?? this.contentType,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      isMultipart: isMultipart ?? this.isMultipart,
      files: files ?? this.files,
      isTruncated: isTruncated ?? this.isTruncated,
      clientType: clientType ?? this.clientType,
      timestamp: timestamp ?? this.timestamp,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'url': url,
        'method': method,
        'headers': headers,
        'queryParameters': queryParameters,
        'body': body,
        if (contentType != null) 'contentType': contentType,
        if (sizeBytes != null) 'sizeBytes': sizeBytes,
        'isMultipart': isMultipart,
        if (files.isNotEmpty)
          'files': files.map((f) => f.toJson()).toList(growable: false),
        'isTruncated': isTruncated,
        'clientType': clientType,
        'timestamp': timestamp.toIso8601String(),
      };
}
