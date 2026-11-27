import 'package:flutter/foundation.dart';

/// Structured error categories separating HTTP non-2xx responses from
/// transport/network-layer exceptions.
enum ApiErrorCategory {
  badRequest,
  unauthorized,
  forbidden,
  notFound,
  validationError,
  tooManyRequests,
  clientError,
  serverError,
  connectionTimeout,
  receiveTimeout,
  sendTimeout,
  networkUnavailable,
  dnsFailure,
  sslError,
  cancelled,
  unknown,
}

extension ApiErrorCategoryX on ApiErrorCategory {
  /// Human-readable label shown in console logs and UI badges.
  String get label {
    switch (this) {
      case ApiErrorCategory.badRequest:
        return '400 Bad Request';
      case ApiErrorCategory.unauthorized:
        return '401 Unauthorized';
      case ApiErrorCategory.forbidden:
        return '403 Forbidden';
      case ApiErrorCategory.notFound:
        return '404 Not Found';
      case ApiErrorCategory.validationError:
        return '422 Validation Error';
      case ApiErrorCategory.tooManyRequests:
        return '429 Too Many Requests';
      case ApiErrorCategory.clientError:
        return 'HTTP Client Error (4xx)';
      case ApiErrorCategory.serverError:
        return 'Server Error (5xx)';
      case ApiErrorCategory.connectionTimeout:
        return 'Connection Timeout';
      case ApiErrorCategory.receiveTimeout:
        return 'Receive Timeout';
      case ApiErrorCategory.sendTimeout:
        return 'Send Timeout';
      case ApiErrorCategory.networkUnavailable:
        return 'Network Unavailable';
      case ApiErrorCategory.dnsFailure:
        return 'DNS Failure';
      case ApiErrorCategory.sslError:
        return 'SSL / TLS Error';
      case ApiErrorCategory.cancelled:
        return 'Request Cancelled';
      case ApiErrorCategory.unknown:
        return 'Unknown Error';
    }
  }

  /// True for HTTP non-2xx response failures (4xx/5xx).
  bool get isHttpError {
    switch (this) {
      case ApiErrorCategory.badRequest:
      case ApiErrorCategory.unauthorized:
      case ApiErrorCategory.forbidden:
      case ApiErrorCategory.notFound:
      case ApiErrorCategory.validationError:
      case ApiErrorCategory.tooManyRequests:
      case ApiErrorCategory.clientError:
      case ApiErrorCategory.serverError:
        return true;
      case ApiErrorCategory.connectionTimeout:
      case ApiErrorCategory.receiveTimeout:
      case ApiErrorCategory.sendTimeout:
      case ApiErrorCategory.networkUnavailable:
      case ApiErrorCategory.dnsFailure:
      case ApiErrorCategory.sslError:
      case ApiErrorCategory.cancelled:
      case ApiErrorCategory.unknown:
        return false;
    }
  }

  /// True for network/transport-level exceptions.
  bool get isNetworkException =>
      !isHttpError && this != ApiErrorCategory.cancelled;
}

/// Captured error metadata for a failed or cancelled API request.
@immutable
class ApiErrorData {
  const ApiErrorData({
    required this.message,
    required this.category,
    required this.timestamp,
    this.statusCode,
    this.errorType,
    this.stackTrace,
  });

  /// Builds an [ApiErrorData] from a non-2xx HTTP status code.
  factory ApiErrorData.fromStatusCode(
    int statusCode, {
    String? message,
    DateTime? timestamp,
  }) {
    final category = classifyStatusCode(statusCode);
    return ApiErrorData(
      message: (message != null && message.trim().isNotEmpty)
          ? message
          : 'HTTP $statusCode: ${category.label}',
      category: category,
      statusCode: statusCode,
      errorType: 'HttpStatusError',
      timestamp: timestamp ?? DateTime.now(),
    );
  }

  /// Builds an [ApiErrorData] by inspecting an arbitrary exception object.
  factory ApiErrorData.fromException(
    Object error, {
    StackTrace? stackTrace,
    int? statusCode,
    ApiErrorCategory? category,
    String? message,
    DateTime? timestamp,
  }) {
    final resolvedMessage = message ?? error.toString();
    final resolvedCategory = category ??
        (statusCode != null
            ? classifyStatusCode(statusCode)
            : classifyException(error, resolvedMessage));
    return ApiErrorData(
      message: resolvedMessage,
      category: resolvedCategory,
      statusCode: statusCode,
      errorType: error.runtimeType.toString(),
      stackTrace: stackTrace?.toString(),
      timestamp: timestamp ?? DateTime.now(),
    );
  }

  /// Human-readable error message.
  final String message;

  /// Classified error category.
  final ApiErrorCategory category;

  /// HTTP status code if the server responded before erroring.
  final int? statusCode;

  /// Runtime class name of the thrown error.
  final String? errorType;

  /// Optional captured stack trace string.
  final String? stackTrace;

  /// Time when the error occurred.
  final DateTime timestamp;

  /// Maps an HTTP status code to an [ApiErrorCategory].
  static ApiErrorCategory classifyStatusCode(int statusCode) {
    switch (statusCode) {
      case 400:
        return ApiErrorCategory.badRequest;
      case 401:
        return ApiErrorCategory.unauthorized;
      case 403:
        return ApiErrorCategory.forbidden;
      case 404:
        return ApiErrorCategory.notFound;
      case 422:
        return ApiErrorCategory.validationError;
      case 429:
        return ApiErrorCategory.tooManyRequests;
      default:
        if (statusCode >= 500) {
          return ApiErrorCategory.serverError;
        }
        if (statusCode >= 400) {
          return ApiErrorCategory.clientError;
        }
        return ApiErrorCategory.unknown;
    }
  }

  /// Classifies an arbitrary Dart/Flutter networking exception.
  static ApiErrorCategory classifyException(Object error,
      [String? rawMessage]) {
    final text = '${error.runtimeType} ${rawMessage ?? error}'.toLowerCase();

    if (text.contains('cancel')) {
      return ApiErrorCategory.cancelled;
    }
    if (text.contains('receive timeout') || text.contains('receivetimeout')) {
      return ApiErrorCategory.receiveTimeout;
    }
    if (text.contains('send timeout') || text.contains('sendtimeout')) {
      return ApiErrorCategory.sendTimeout;
    }
    if (text.contains('timeout') || text.contains('timed out')) {
      return ApiErrorCategory.connectionTimeout;
    }
    if (text.contains('handshake') ||
        text.contains('certificate') ||
        text.contains('tls') ||
        text.contains('ssl')) {
      return ApiErrorCategory.sslError;
    }
    if (text.contains('failed host lookup') ||
        text.contains('nodename nor servname') ||
        text.contains('name or service not known') ||
        text.contains('dns')) {
      return ApiErrorCategory.dnsFailure;
    }
    if (text.contains('socketexception') ||
        text.contains('network is unreachable') ||
        text.contains('connection refused') ||
        text.contains('connection closed') ||
        text.contains('connection reset') ||
        text.contains('xmlhttprequest') ||
        text.contains('failed to fetch') ||
        text.contains('clientexception')) {
      return ApiErrorCategory.networkUnavailable;
    }
    return ApiErrorCategory.unknown;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'message': message,
        'category': category.name,
        'categoryLabel': category.label,
        if (statusCode != null) 'statusCode': statusCode,
        if (errorType != null) 'errorType': errorType,
        if (stackTrace != null) 'stackTrace': stackTrace,
        'timestamp': timestamp.toIso8601String(),
      };
}
