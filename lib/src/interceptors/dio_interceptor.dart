import 'package:dio/dio.dart';

import '../models/api_error.dart';
import '../models/api_request.dart';
import '../services/api_event_manager.dart';
import '../utils/json_formatter.dart';

/// Dio [Interceptor] that automatically captures outgoing requests, responses,
/// multipart upload metadata, errors, and execution durations without modifying
/// the underlying API traffic.
class ApiInspectorDioInterceptor extends Interceptor {
  ApiInspectorDioInterceptor(this._eventManager, {Dio? dio})
      : _dioRef = dio != null ? WeakReference<Dio>(dio) : null;

  /// Internal Dio `RequestOptions.extra` key storing the generated event ID.
  static const String eventIdExtraKey = '__flutter_auto_api_inspector_id__';

  /// Internal Dio `RequestOptions.extra` key tagging replayed requests.
  static const String replayedFromExtraKey =
      '__flutter_auto_api_inspector_replayed_from__';

  final ApiEventManager _eventManager;
  final WeakReference<Dio>? _dioRef;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    try {
      dynamic capturedBody = options.data;
      var isMultipart = false;
      var files = const <MultipartFileMetadata>[];

      if (options.data is FormData) {
        final formData = options.data as FormData;
        isMultipart = true;
        final fieldsMap = <String, dynamic>{};
        for (final field in formData.fields) {
          if (fieldsMap.containsKey(field.key)) {
            final existing = fieldsMap[field.key];
            if (existing is List) {
              existing.add(field.value);
            } else {
              fieldsMap[field.key] = <dynamic>[existing, field.value];
            }
          } else {
            fieldsMap[field.key] = field.value;
          }
        }
        files = formData.files
            .map(
              (entry) => MultipartFileMetadata(
                fieldName: entry.key,
                filename: entry.value.filename,
                contentType: entry.value.contentType?.toString(),
                length: entry.value.length,
              ),
            )
            .toList(growable: false);
        capturedBody = fieldsMap;
      } else if (options.data is Stream) {
        capturedBody = '<Streamed request body>';
      }

      final extraKey = _eventManager.config.screenExtraKey;
      final rawScreenOverride = options.extra[extraKey];
      final screenOverride =
          rawScreenOverride is String ? rawScreenOverride : null;

      final callerKey = _eventManager.config.callerExtraKey;
      final rawCallerOverride = options.extra[callerKey];
      final callerOverride =
          rawCallerOverride is String ? rawCallerOverride : null;

      final rawReplayedFrom = options.extra[replayedFromExtraKey];
      final replayedFromEventId =
          rawReplayedFrom is String ? rawReplayedFrom : null;

      // Dio captures `sourceStackTrace` synchronously at `DioMixin.request`
      // invocation before entering the asynchronous interceptor queue.
      // ignore: invalid_use_of_internal_member
      final dioSourceStack = options.sourceStackTrace;

      final eventId = _eventManager.recordRequestStart(
        url: options.uri.toString(),
        method: options.method,
        headers: Map<String, dynamic>.from(options.headers),
        queryParameters: Map<String, dynamic>.from(options.queryParameters),
        body: capturedBody,
        contentType: options.contentType,
        isMultipart: isMultipart,
        files: files,
        clientType: 'dio',
        screenNameOverride: screenOverride,
        callerOverride: callerOverride,
        replayedFromEventId: replayedFromEventId,
        clientAdapter: _dioRef?.target,
        sourceStackTrace: dioSourceStack,
        fallbackStackTrace: StackTrace.current,
      );

      if (eventId != null) {
        options.extra[eventIdExtraKey] = eventId;
      }
    } catch (_) {
      // Never interfere with the original request.
    }

    handler.next(options);
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    try {
      final eventId = response.requestOptions.extra[eventIdExtraKey] as String?;
      final isStream =
          response.requestOptions.responseType == ResponseType.stream ||
              response.data is ResponseBody;

      final headersMap = _flattenHeaders(response.headers);
      final contentLengthHeader =
          response.headers.value(Headers.contentLengthHeader);
      final declaredBytes = contentLengthHeader != null
          ? int.tryParse(contentLengthHeader)
          : null;

      _eventManager.recordResponse(
        eventId: eventId,
        statusCode: response.statusCode,
        statusMessage: response.statusMessage,
        headers: headersMap,
        body: isStream ? null : response.data,
        contentType: response.headers.value(Headers.contentTypeHeader),
        sizeBytes: declaredBytes ??
            (isStream ? null : JsonFormatter.estimateByteSize(response.data)),
        isStream: isStream,
      );
    } catch (_) {
      // Never interfere with the original response.
    }

    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    try {
      final eventId = err.requestOptions.extra[eventIdExtraKey] as String?;
      final response = err.response;
      final isStream = err.requestOptions.responseType == ResponseType.stream ||
          response?.data is ResponseBody;

      final category = _mapDioErrorCategory(err);
      final isCancelled = err.type == DioExceptionType.cancel;

      _eventManager.recordError(
        eventId: eventId,
        error: err.error ?? err,
        stackTrace: err.stackTrace,
        category: category,
        message: _buildErrorMessage(err),
        statusCode: response?.statusCode,
        statusMessage: response?.statusMessage,
        responseHeaders:
            response != null ? _flattenHeaders(response.headers) : null,
        responseBody: isStream ? null : response?.data,
        responseSizeBytes:
            isStream ? null : JsonFormatter.estimateByteSize(response?.data),
        isCancelled: isCancelled,
      );
    } catch (_) {
      // Never interfere with original error propagation.
    }

    handler.next(err);
  }

  static Map<String, dynamic> _flattenHeaders(Headers headers) {
    final map = <String, dynamic>{};
    headers.forEach((name, values) {
      map[name] = values.length == 1 ? values.first : List<String>.from(values);
    });
    return map;
  }

  static ApiErrorCategory _mapDioErrorCategory(DioException err) {
    switch (err.type) {
      case DioExceptionType.connectionTimeout:
        return ApiErrorCategory.connectionTimeout;
      case DioExceptionType.sendTimeout:
        return ApiErrorCategory.sendTimeout;
      case DioExceptionType.receiveTimeout:
        return ApiErrorCategory.receiveTimeout;
      case DioExceptionType.badCertificate:
        return ApiErrorCategory.sslError;
      case DioExceptionType.cancel:
        return ApiErrorCategory.cancelled;
      case DioExceptionType.badResponse:
        final status = err.response?.statusCode;
        if (status != null) {
          return ApiErrorData.classifyStatusCode(status);
        }
        return ApiErrorCategory.unknown;
      case DioExceptionType.connectionError:
        final inner = err.error ?? err;
        final classified = ApiErrorData.classifyException(inner, err.message);
        return classified == ApiErrorCategory.unknown
            ? ApiErrorCategory.networkUnavailable
            : classified;
      case DioExceptionType.unknown:
        return ApiErrorData.classifyException(err.error ?? err, err.message);
      default:
        if (err.type.name.toLowerCase().contains('timeout')) {
          return ApiErrorCategory.receiveTimeout;
        }
        return ApiErrorData.classifyException(err.error ?? err, err.message);
    }
  }

  static String _buildErrorMessage(DioException err) {
    final status = err.response?.statusCode;
    final statusMsg = err.response?.statusMessage;
    if (status != null && statusMsg != null && statusMsg.isNotEmpty) {
      return 'HTTP $status $statusMsg';
    }
    if (err.message != null && err.message!.trim().isNotEmpty) {
      return err.message!.trim();
    }
    if (err.error != null) {
      return err.error.toString();
    }
    return err.toString();
  }
}
