import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/api_error.dart';
import '../models/api_request.dart';
import '../models/mock_rule.dart';
import '../services/api_event_manager.dart';

/// [http.BaseClient] wrapper that intercepts `package:http` requests, responses,
/// multipart uploads, and errors across Android, iOS, and Web using a
/// **non-blocking passive stream tee**.
///
/// `send()` returns the [http.StreamedResponse] immediately as soon as response
/// headers arrive — chunks flow directly to the caller at native network speed
/// while copying at most `maxBodyBytes` for inspection.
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
    MockRule? matchedMock;
    final callerStack = StackTrace.current;

    try {
      dynamic requestBody;
      int? requestSizeBytes = request.contentLength;
      var isMultipart = false;
      var files = const <MultipartFileMetadata>[];

      if (request is http.Request) {
        final bytes = request.bodyBytes;
        requestSizeBytes = bytes.length;
        if (bytes.isNotEmpty) {
          final maxBytes = _eventManager.config.maxBodyBytes;
          if (bytes.length > maxBytes) {
            requestBody = bytes;
          } else {
            requestBody = request.body;
          }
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

      matchedMock = _eventManager.matchMockRule(
        url: request.url.toString(),
        method: request.method,
      );
      final mockInfo = matchedMock != null
          ? MockMatchInfo(
              ruleId: matchedMock.id,
              ruleName: matchedMock.name,
              mode: matchedMock.mode,
              summaryBadge: matchedMock.summaryBadge,
              injectedDelay: matchedMock.delay,
            )
          : null;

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
        mockInfo: mockInfo,
        clientAdapter: this,
        sourceStackTrace: callerStack,
      );
    } catch (_) {
      // Never fail outgoing requests due to inspector capture errors.
    }

    if (matchedMock != null) {
      if (matchedMock.delay > Duration.zero) {
        await Future<void>.delayed(matchedMock.delay);
      }
      if (matchedMock.mode == MockRuleMode.forceOffline) {
        final err = http.ClientException(
          matchedMock.offlineErrorMessage,
          request.url,
        );
        _eventManager.recordError(
          eventId: eventId,
          error: err,
          category: ApiErrorCategory.networkUnavailable,
          message: matchedMock.offlineErrorMessage,
        );
        throw err;
      }
      if (matchedMock.mode == MockRuleMode.customResponse) {
        final bodyString = matchedMock.responseBody == null
            ? ''
            : (matchedMock.responseBody is String
                ? matchedMock.responseBody as String
                : jsonEncode(matchedMock.responseBody));
        final bodyBytes = utf8.encode(bodyString);
        final headers = Map<String, String>.from(matchedMock.responseHeaders);
        _eventManager.recordResponse(
          eventId: eventId,
          statusCode: matchedMock.statusCode,
          statusMessage: 'Mocked',
          headers: headers,
          body: matchedMock.responseBody,
          contentType: _lookupHeader(headers, 'content-type'),
          sizeBytes: bodyBytes.length,
        );
        return http.StreamedResponse(
          Stream<List<int>>.value(bodyBytes),
          matchedMock.statusCode,
          contentLength: bodyBytes.length,
          request: request,
          headers: headers,
          reasonPhrase: 'Mocked',
        );
      }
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
    final maxBodyBytes = _eventManager.config.maxBodyBytes;
    final isStreamingContent = _isStreamingResponse(
      contentType: contentType,
      contentLength: response.contentLength,
      maxBodyBytes: maxBodyBytes,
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

    // Passive stream tee: forwards every chunk immediately to the caller while
    // capturing at most (maxBodyBytes + 1) bytes for the inspector.
    final capturedBuilder = BytesBuilder(copy: false);
    var totalBytes = 0;
    var overflowed = false;
    var finalized = false;
    final responseHeadersSnapshot = Map<String, dynamic>.from(response.headers);

    void finalizeSuccess() {
      if (finalized) return;
      finalized = true;
      try {
        final dynamic decodedBody;
        if (overflowed) {
          final previewBytes = capturedBuilder.takeBytes();
          final previewLimit =
              previewBytes.length < 4096 ? previewBytes.length : 4096;
          String previewText;
          try {
            previewText = utf8.decode(
              previewBytes.sublist(0, previewLimit),
              allowMalformed: true,
            );
          } catch (_) {
            previewText = '<Binary payload>';
          }
          decodedBody = '$previewText\n\n... [TRUNCATED: response size '
              '$totalBytes bytes exceeded maxBodyBytes ($maxBodyBytes bytes)]';
        } else {
          decodedBody = _decodeBody(capturedBuilder.takeBytes(), contentType);
        }

        _eventManager.recordResponse(
          eventId: eventId,
          statusCode: response.statusCode,
          statusMessage: response.reasonPhrase,
          headers: responseHeadersSnapshot,
          body: decodedBody,
          contentType: contentType,
          sizeBytes: totalBytes,
          isStream: false,
        );
      } catch (_) {
        // Never interfere with host app stream completion.
      }
    }

    void finalizeError(Object error, StackTrace stackTrace) {
      if (finalized) return;
      finalized = true;
      _eventManager.recordError(
        eventId: eventId,
        error: error,
        stackTrace: stackTrace,
        statusCode: response.statusCode,
        statusMessage: response.reasonPhrase,
        responseHeaders: responseHeadersSnapshot,
      );
    }

    final teedStream = Stream<List<int>>.eventTransformed(
      response.stream,
      (EventSink<List<int>> sink) => _TeeByteSink(
        sink: sink,
        onChunk: (chunk) {
          totalBytes += chunk.length;
          if (!overflowed) {
            if (capturedBuilder.length + chunk.length <= maxBodyBytes) {
              capturedBuilder.add(chunk);
            } else {
              final remaining = maxBodyBytes - capturedBuilder.length;
              if (remaining > 0) {
                capturedBuilder.add(chunk.sublist(0, remaining));
              }
              overflowed = true;
            }
          }
        },
        onErrorCallback: finalizeError,
        onDoneCallback: finalizeSuccess,
      ),
    );

    return http.StreamedResponse(
      teedStream,
      response.statusCode,
      contentLength: response.contentLength,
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
    if (contentLength != null && contentLength > maxBodyBytes * 4) {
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

class _TeeByteSink implements EventSink<List<int>> {
  _TeeByteSink({
    required this.sink,
    required this.onChunk,
    required this.onErrorCallback,
    required this.onDoneCallback,
  });

  final EventSink<List<int>> sink;
  final void Function(List<int> chunk) onChunk;
  final void Function(Object error, StackTrace stackTrace) onErrorCallback;
  final void Function() onDoneCallback;

  @override
  void add(List<int> data) {
    try {
      onChunk(data);
    } catch (_) {}
    sink.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {
    try {
      onErrorCallback(error, stackTrace ?? StackTrace.empty);
    } catch (_) {}
    sink.addError(error, stackTrace);
  }

  @override
  void close() {
    try {
      onDoneCallback();
    } catch (_) {}
    sink.close();
  }
}
