import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/api_request.dart';
import '../services/api_event_manager.dart';

/// [http.BaseClient] wrapper that transparently intercepts all `package:http`
/// requests, responses, multipart uploads, and errors across Android, iOS, and Web.
class ApiInspectorHttpClient extends http.BaseClient {
  ApiInspectorHttpClient(
    this._eventManager, {
    http.Client? inner,
  }) : _inner = inner ?? http.Client();

  final ApiEventManager _eventManager;
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    String? eventId;

    try {
      dynamic requestBody;
      int? requestSizeBytes = request.contentLength;
      var isMultipart = false;
      var files = const <MultipartFileMetadata>[];

      if (request is http.Request) {
        final bytes = request.bodyBytes;
        requestSizeBytes = bytes.length;
        if (bytes.isNotEmpty) {
          requestBody = request.body;
        }
      } else if (request is http.MultipartRequest) {
        isMultipart = true;
        requestBody = Map<String, dynamic>.from(request.fields);
        files = request.files
            .map(
              (f) => MultipartFileMetadata(
                fieldName: f.field,
                filename: f.filename,
                contentType: f.contentType.toString(),
                length: f.length,
              ),
            )
            .toList(growable: false);
      } else if (request is http.StreamedRequest) {
        requestBody = '<Streamed request body>';
      }

      eventId = _eventManager.recordRequestStart(
        url: request.url.toString(),
        method: request.method,
        headers: Map<String, dynamic>.from(request.headers),
        queryParameters: Map<String, dynamic>.from(request.url.queryParameters),
        body: requestBody,
        contentType: _lookupHeader(request.headers, 'content-type'),
        sizeBytes: requestSizeBytes,
        isMultipart: isMultipart,
        files: files,
        clientType: 'http',
      );
    } catch (_) {
      // Never fail outgoing requests due to inspector capture errors.
    }

    final http.StreamedResponse response;
    try {
      response = await _inner.send(request);
    } catch (error, stackTrace) {
      _eventManager.recordError(
        eventId: eventId,
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }

    if (eventId == null || !_eventManager.config.enabled) {
      return response;
    }

    final contentType = _lookupHeader(response.headers, 'content-type');
    final isStreamingContent = _isStreamingResponse(
      contentType: contentType,
      contentLength: response.contentLength,
      maxBodyBytes: _eventManager.config.maxBodyBytes,
    );

    if (isStreamingContent && !_eventManager.config.captureStreamBodies) {
      _eventManager.recordResponse(
        eventId: eventId,
        statusCode: response.statusCode,
        statusMessage: response.reasonPhrase,
        headers: Map<String, dynamic>.from(response.headers),
        contentType: contentType,
        sizeBytes: response.contentLength,
        isStream: true,
      );
      return response;
    }

    // Buffer stream transparently so callers still receive the complete payload.
    final Uint8List bytes;
    try {
      bytes = await response.stream.toBytes();
    } catch (error, stackTrace) {
      _eventManager.recordError(
        eventId: eventId,
        error: error,
        stackTrace: stackTrace,
        statusCode: response.statusCode,
        statusMessage: response.reasonPhrase,
        responseHeaders: Map<String, dynamic>.from(response.headers),
      );
      rethrow;
    }

    try {
      final decodedBody = _decodeBody(bytes, contentType);
      _eventManager.recordResponse(
        eventId: eventId,
        statusCode: response.statusCode,
        statusMessage: response.reasonPhrase,
        headers: Map<String, dynamic>.from(response.headers),
        body: decodedBody,
        contentType: contentType,
        sizeBytes: bytes.length,
        isStream: false,
      );
    } catch (_) {
      // Ignore inspector recording errors; always return intact response.
    }

    return http.StreamedResponse(
      Stream<List<int>>.value(bytes),
      response.statusCode,
      contentLength: bytes.length,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() {
    _inner.close();
    super.close();
  }

  static String? _lookupHeader(Map<String, String> headers, String lowerKey) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lowerKey) {
        return entry.value;
      }
    }
    return null;
  }

  static bool _isStreamingResponse({
    required String? contentType,
    required int? contentLength,
    required int maxBodyBytes,
  }) {
    final lower = (contentType ?? '').toLowerCase();
    if (lower.contains('text/event-stream') ||
        lower.contains('application/octet-stream') ||
        lower.startsWith('video/') ||
        lower.startsWith('audio/')) {
      return true;
    }
    if (contentLength != null && contentLength > maxBodyBytes * 2) {
      return true;
    }
    return false;
  }

  static dynamic _decodeBody(Uint8List bytes, String? contentType) {
    if (bytes.isEmpty) return null;
    final lower = (contentType ?? '').toLowerCase();
    if (lower.startsWith('image/') ||
        lower.contains('application/pdf') ||
        lower.contains('application/zip')) {
      return bytes;
    }
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return bytes;
    }
  }
}
