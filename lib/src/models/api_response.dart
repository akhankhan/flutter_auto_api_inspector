import 'package:flutter/foundation.dart';

/// Captured details of an HTTP response.
@immutable
class ApiResponseData {
  const ApiResponseData({
    required this.receivedAt,
    this.statusCode,
    this.statusMessage,
    this.headers = const <String, dynamic>{},
    this.body,
    this.contentType,
    this.sizeBytes,
    this.isTruncated = false,
    this.isStream = false,
  });

  /// HTTP status code (e.g. 200, 404, 500).
  final int? statusCode;

  /// Optional HTTP reason phrase (e.g. `OK`, `Not Found`).
  final String? statusMessage;

  /// Captured response headers (sensitive headers masked).
  final Map<String, dynamic> headers;

  /// Captured response payload (parsed JSON, String, or metadata summary).
  final dynamic body;

  /// Response Content-Type header value if available.
  final String? contentType;

  /// Approximate size in bytes when measurable.
  final int? sizeBytes;

  /// Whether the response body exceeded the capture limit and was truncated.
  final bool isTruncated;

  /// Whether the response was handled as a stream (metadata-only capture).
  final bool isStream;

  /// Timestamp when the response was received.
  final DateTime receivedAt;

  /// Returns true when the status code is in the 2xx range.
  bool get isSuccess =>
      statusCode != null && statusCode! >= 200 && statusCode! < 300;

  ApiResponseData copyWith({
    int? statusCode,
    String? statusMessage,
    Map<String, dynamic>? headers,
    dynamic body,
    String? contentType,
    int? sizeBytes,
    bool? isTruncated,
    bool? isStream,
    DateTime? receivedAt,
  }) {
    return ApiResponseData(
      statusCode: statusCode ?? this.statusCode,
      statusMessage: statusMessage ?? this.statusMessage,
      headers: headers ?? this.headers,
      body: body ?? this.body,
      contentType: contentType ?? this.contentType,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      isTruncated: isTruncated ?? this.isTruncated,
      isStream: isStream ?? this.isStream,
      receivedAt: receivedAt ?? this.receivedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        if (statusCode != null) 'statusCode': statusCode,
        if (statusMessage != null) 'statusMessage': statusMessage,
        'headers': headers,
        'body': body,
        if (contentType != null) 'contentType': contentType,
        if (sizeBytes != null) 'sizeBytes': sizeBytes,
        'isTruncated': isTruncated,
        'isStream': isStream,
        'receivedAt': receivedAt.toIso8601String(),
      };
}
