import 'dart:collection';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;

import '../interceptors/dio_interceptor.dart';
import '../interceptors/http_interceptor.dart';
import '../models/api_event.dart';
import '../models/replay_request.dart';
import '../tracking/caller_resolver.dart';
import '../tracking/screen_resolver.dart';
import '../utils/json_formatter.dart';
import 'api_event_manager.dart';

/// Executes 1-tap **Request Replay** and **Edit & Replay** (Mini Postman)
/// requests directly from inside the In-App API Inspector.
///
/// Security-first design:
/// - Retains a bounded, in-memory-only snapshot of raw headers/query/body for
///   active debug sessions (never logged, never displayed unmasked, never
///   exported to JSON, and purged on `clearHistory()` / `dispose()`).
/// - When editing a request, headers or JSON fields left at `***MASKED***`
///   transparently substitute their original session values on dispatch so
///   authenticated endpoints replay cleanly without exposing secrets in the UI.
/// - Reuses the original attached `Dio` or `ApiInspectorHttpClient` adapter
///   (via `WeakReference`) whenever available so custom adapters, mock servers,
///   and auth interceptors work automatically.
class RequestReplayService {
  RequestReplayService({required this.eventManager});

  final ApiEventManager eventManager;

  final ListQueue<String> _order = ListQueue<String>();
  final Map<String, ReplaySnapshot> _snapshots = <String, ReplaySnapshot>{};
  Dio? _fallbackDio;

  /// Records a bounded in-memory replay snapshot for [eventId].
  void storeSnapshot(String eventId, ReplaySnapshot snapshot) {
    if (!eventManager.config.enableRequestReplay ||
        !eventManager.config.enabled) {
      return;
    }
    if (!_snapshots.containsKey(eventId)) {
      _order.addLast(eventId);
    }
    _snapshots[eventId] = snapshot;
    _enforceLimit();
  }

  /// Returns true if an in-memory raw snapshot exists for [eventId].
  bool hasSnapshot(String eventId) => _snapshots.containsKey(eventId);

  /// Clears all retained replay snapshots from memory.
  void clear() {
    _order.clear();
    _snapshots.clear();
  }

  /// Builds a safe, masked [ReplayRequestSpec] pre-populated for the Edit &
  /// Replay UI (never exposes real secret tokens in text fields).
  ReplayRequestSpec buildEditableSpec(ApiEvent event) {
    final parsedUri = event.request.uri ?? Uri.tryParse(event.url);
    final baseUrl = _stripQueryFromUri(parsedUri) ?? event.url;

    final headers = <String, String>{};
    event.requestHeaders.forEach((key, value) {
      final lower = key.toLowerCase();
      if (_isTransportManagedHeader(lower)) return;
      if (value is List) {
        headers[key] = value.join(', ');
      } else if (value != null) {
        headers[key] = '$value';
      }
    });

    final queryParams = <String, String>{};
    event.queryParameters.forEach((key, value) {
      if (value != null) {
        queryParams[key] = '$value';
      }
    });

    String? bodyText;
    final body = event.requestBody;
    if (body != null) {
      if (body is Map || body is List) {
        bodyText = JsonFormatter.prettyPrint(body);
      } else {
        final rawStr = '$body';
        final decoded = JsonFormatter.tryDecode(rawStr);
        bodyText = (decoded is Map || decoded is List)
            ? JsonFormatter.prettyPrint(decoded)
            : rawStr;
      }
    }

    return ReplayRequestSpec(
      method: event.method.toUpperCase(),
      url: baseUrl,
      headers: headers,
      queryParameters: queryParams,
      body: bodyText,
      contentType: event.request.contentType,
    );
  }

  /// Replays [originalEvent] immediately (1-tap) or with edited [overrideSpec].
  ///
  /// Always captures the resulting call as a new [ApiEvent] tagged with
  /// `replayedFromEventId = originalEvent.id` and never throws uncaught errors.
  Future<ReplayResult> replay(
    ApiEvent originalEvent, {
    ReplayRequestSpec? overrideSpec,
  }) async {
    final stopwatch = Stopwatch()..start();
    final config = eventManager.config;
    if (!config.enabled || !config.enableRequestReplay) {
      return ReplayResult(
        success: false,
        errorMessage: 'Request replay is disabled in ApiInspectorConfig.',
        duration: stopwatch.elapsed,
      );
    }

    final snapshot = _snapshots[originalEvent.id];
    final resolvedSpec = _resolveDispatchSpec(
      originalEvent: originalEvent,
      snapshot: snapshot,
      overrideSpec: overrideSpec,
    );

    if (resolvedSpec.error != null) {
      return ReplayResult(
        success: false,
        errorMessage: resolvedSpec.error,
        duration: stopwatch.elapsed,
      );
    }

    final spec = resolvedSpec.spec!;

    // Optional user-supplied custom replay handler.
    if (config.replayHandler != null) {
      try {
        return await config.replayHandler!(originalEvent, spec);
      } catch (e) {
        return ReplayResult(
          success: false,
          errorMessage: '$e',
          duration: stopwatch.elapsed,
        );
      }
    }

    final adapter = snapshot?.clientAdapterRef?.target;
    if (adapter is Dio) {
      return _dispatchViaDio(
        dio: adapter,
        originalEvent: originalEvent,
        spec: spec,
        stopwatch: stopwatch,
      );
    }

    if (adapter is ApiInspectorHttpClient) {
      return _dispatchViaHttpClient(
        client: adapter,
        originalEvent: originalEvent,
        spec: spec,
        stopwatch: stopwatch,
      );
    }

    // Fallback: built-in Dio pre-wired with ApiInspectorDioInterceptor.
    final fallbackDio = _ensureFallbackDio();
    return _dispatchViaDio(
      dio: fallbackDio,
      originalEvent: originalEvent,
      spec: spec,
      stopwatch: stopwatch,
    );
  }

  Future<ReplayResult> _dispatchViaDio({
    required Dio dio,
    required ApiEvent originalEvent,
    required ReplayRequestSpec spec,
    required Stopwatch stopwatch,
  }) async {
    final config = eventManager.config;
    String? capturedEventId;

    // Deduplicate Content-Type header vs Options.contentType for Dio 5 safety.
    String? contentType = spec.contentType;
    final cleanHeaders = <String, dynamic>{};
    spec.headers.forEach((key, value) {
      final lower = key.toLowerCase();
      if (_isTransportManagedHeader(lower)) return;
      if (lower == 'content-type') {
        contentType = value;
      } else {
        cleanHeaders[key] = value;
      }
    });

    final method = spec.method.toUpperCase();
    final hasBody = spec.body != null && method != 'GET' && method != 'HEAD';
    if (hasBody &&
        (spec.body is Map || spec.body is List) &&
        (contentType == null || contentType!.isEmpty)) {
      contentType = Headers.jsonContentType;
    }

    final extra = <String, dynamic>{
      ApiInspectorDioInterceptor.replayedFromExtraKey: originalEvent.id,
      config.screenExtraKey: originalEvent.screenName,
      config.callerExtraKey: 'InspectorReplay',
    };

    try {
      final response = await ReplayZoneContext.run<Future<Response<dynamic>>>(
        replayedFromEventId: originalEvent.id,
        onEventIdCaptured: (id) => capturedEventId = id,
        body: () => dio.request<dynamic>(
          spec.url,
          data: hasBody ? spec.body : null,
          options: Options(
            method: method,
            headers: cleanHeaders.isEmpty ? null : cleanHeaders,
            contentType: hasBody ? contentType : null,
            extra: extra,
          ),
        ),
      );

      capturedEventId ??= response.requestOptions
          .extra[ApiInspectorDioInterceptor.eventIdExtraKey] as String?;
      final code = response.statusCode;
      final ok = code != null && code >= 200 && code < 400;

      return ReplayResult(
        eventId: capturedEventId,
        statusCode: code,
        success: ok,
        errorMessage: ok
            ? null
            : 'HTTP ${code ?? ''} ${response.statusMessage ?? ''}'.trim(),
        duration: stopwatch.elapsed,
      );
    } on DioException catch (err) {
      capturedEventId ??= err.requestOptions
          .extra[ApiInspectorDioInterceptor.eventIdExtraKey] as String?;
      final code = err.response?.statusCode;
      final message = code != null
          ? 'HTTP $code ${err.response?.statusMessage ?? ''}'.trim()
          : (err.message ?? err.error?.toString() ?? 'Request failed');

      return ReplayResult(
        eventId: capturedEventId,
        statusCode: code,
        success: false,
        errorMessage: message,
        duration: stopwatch.elapsed,
      );
    } catch (e) {
      return ReplayResult(
        eventId: capturedEventId,
        success: false,
        errorMessage: '$e',
        duration: stopwatch.elapsed,
      );
    }
  }

  Future<ReplayResult> _dispatchViaHttpClient({
    required ApiInspectorHttpClient client,
    required ApiEvent originalEvent,
    required ReplayRequestSpec spec,
    required Stopwatch stopwatch,
  }) async {
    String? capturedEventId;
    final uri = Uri.parse(spec.url);
    final method = spec.method.toUpperCase();
    final req = http.Request(method, uri);

    String? contentType = spec.contentType;
    spec.headers.forEach((key, value) {
      final lower = key.toLowerCase();
      if (_isTransportManagedHeader(lower)) return;
      if (lower == 'content-type') {
        contentType = value;
      } else {
        req.headers[key] = value;
      }
    });

    final hasBody = spec.body != null && method != 'GET' && method != 'HEAD';
    if (hasBody) {
      if (spec.body is Map || spec.body is List) {
        req.body = jsonEncode(spec.body);
        contentType ??= 'application/json';
      } else {
        req.body = '${spec.body}';
      }
    }
    if (contentType != null && contentType!.isNotEmpty) {
      req.headers['content-type'] = contentType!;
    }

    try {
      final streamed =
          await ScreenResolver.runWithScreen<Future<http.StreamedResponse>>(
        originalEvent.screenName,
        () => CallerResolver.runWithCaller<Future<http.StreamedResponse>>(
          'InspectorReplay',
          () => ReplayZoneContext.run<Future<http.StreamedResponse>>(
            replayedFromEventId: originalEvent.id,
            onEventIdCaptured: (id) => capturedEventId = id,
            body: () => client.send(req),
          ),
        ),
      );

      // Drain stream so ApiInspectorHttpClient's passive tee finalizes the
      // captured response body and duration immediately.
      await streamed.stream.drain<void>();

      final code = streamed.statusCode;
      final ok = code >= 200 && code < 400;
      return ReplayResult(
        eventId: capturedEventId,
        statusCode: code,
        success: ok,
        errorMessage:
            ok ? null : 'HTTP $code ${streamed.reasonPhrase ?? ''}'.trim(),
        duration: stopwatch.elapsed,
      );
    } catch (e) {
      return ReplayResult(
        eventId: capturedEventId,
        success: false,
        errorMessage: '$e',
        duration: stopwatch.elapsed,
      );
    }
  }

  _ResolvedDispatch _resolveDispatchSpec({
    required ApiEvent originalEvent,
    required ReplaySnapshot? snapshot,
    required ReplayRequestSpec? overrideSpec,
  }) {
    final mask = eventManager.config.maskPlaceholder;

    // 1-tap instant replay without edits: use original raw snapshot directly.
    if (overrideSpec == null) {
      final rawUrl = snapshot?.url ?? originalEvent.url;
      final parsed = Uri.tryParse(rawUrl);
      if (parsed == null ||
          (!parsed.isScheme('http') && !parsed.isScheme('https'))) {
        return const _ResolvedDispatch(
          error: 'Cannot replay: invalid or missing http/https URL.',
        );
      }

      final headers = <String, String>{};
      final sourceHeaders =
          snapshot?.rawHeaders ?? originalEvent.requestHeaders;
      sourceHeaders.forEach((key, value) {
        final lower = key.toLowerCase();
        if (_isTransportManagedHeader(lower)) return;
        if (value is List) {
          headers[key] = value.join(', ');
        } else if (value != null) {
          headers[key] = '$value';
        }
      });

      return _ResolvedDispatch(
        spec: ReplayRequestSpec(
          method: (snapshot?.method ?? originalEvent.method).toUpperCase(),
          url: rawUrl,
          headers: headers,
          body: snapshot?.rawBody ?? originalEvent.requestBody,
          contentType:
              snapshot?.contentType ?? originalEvent.request.contentType,
        ),
      );
    }

    // Edit & Replay path: validate URL, restore unchanged masked secrets, and
    // parse edited JSON bodies cleanly.
    final trimmedUrl = overrideSpec.url.trim();
    final parsed = Uri.tryParse(trimmedUrl);
    if (parsed == null ||
        (!parsed.isScheme('http') && !parsed.isScheme('https')) ||
        parsed.host.isEmpty) {
      return const _ResolvedDispatch(
        error: 'Please enter a valid URL starting with http:// or https://',
      );
    }

    // Merge inline URL query params + edited queryParameters map, restoring
    // unchanged masked values from snapshot.
    final mergedQuery = <String, String>{};
    parsed.queryParameters.forEach((key, value) {
      mergedQuery[key] = _restoreMaskedValue(
        key: key,
        value: value,
        mask: mask,
        rawSource: snapshot?.rawQueryParameters,
      );
    });
    overrideSpec.queryParameters.forEach((key, value) {
      final trimmedKey = key.trim();
      if (trimmedKey.isEmpty) return;
      mergedQuery[trimmedKey] = _restoreMaskedValue(
        key: trimmedKey,
        value: value,
        mask: mask,
        rawSource: snapshot?.rawQueryParameters,
      );
    });

    final baseNoQuery = _stripQueryFromUri(parsed) ?? trimmedUrl;
    final finalUri = mergedQuery.isEmpty
        ? Uri.parse(baseNoQuery)
        : Uri.parse(baseNoQuery).replace(queryParameters: mergedQuery);

    // Restore unchanged masked headers from raw snapshot.
    final resolvedHeaders = <String, String>{};
    overrideSpec.headers.forEach((key, value) {
      final trimmedKey = key.trim();
      if (trimmedKey.isEmpty) return;
      if (_isTransportManagedHeader(trimmedKey.toLowerCase())) return;
      resolvedHeaders[trimmedKey] = _restoreMaskedValue(
        key: trimmedKey,
        value: value,
        mask: mask,
        rawSource: snapshot?.rawHeaders,
        caseInsensitive: true,
      );
    });

    // Parse & unmask edited body.
    final resolvedBody = _parseAndRestoreBody(
      editedBody: overrideSpec.body,
      rawBody: snapshot?.rawBody,
      mask: mask,
    );

    return _ResolvedDispatch(
      spec: ReplayRequestSpec(
        method: overrideSpec.method.trim().toUpperCase(),
        url: finalUri.toString(),
        headers: resolvedHeaders,
        queryParameters: mergedQuery,
        body: resolvedBody,
        contentType: overrideSpec.contentType,
      ),
    );
  }

  Dio _ensureFallbackDio() {
    if (_fallbackDio != null) return _fallbackDio!;
    final dio = Dio();
    dio.interceptors.add(ApiInspectorDioInterceptor(eventManager, dio: dio));
    _fallbackDio = dio;
    return dio;
  }

  void _enforceLimit() {
    final limit = eventManager.config.maxRequests;
    while (_order.length > limit) {
      final oldestId = _order.removeFirst();
      _snapshots.remove(oldestId);
    }
  }

  static bool _isTransportManagedHeader(String lowerKey) {
    return lowerKey == 'content-length' ||
        lowerKey == 'host' ||
        lowerKey.startsWith(':');
  }

  static String? _stripQueryFromUri(Uri? uri) {
    if (uri == null) return null;
    return Uri(
      scheme: uri.scheme,
      userInfo: uri.userInfo.isNotEmpty ? uri.userInfo : null,
      host: uri.host.isNotEmpty ? uri.host : null,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
      fragment: uri.hasFragment ? uri.fragment : null,
    ).toString();
  }

  static String _restoreMaskedValue({
    required String key,
    required String value,
    required String mask,
    required Map<String, dynamic>? rawSource,
    bool caseInsensitive = false,
  }) {
    if (value != mask || rawSource == null || rawSource.isEmpty) {
      return value;
    }
    if (!caseInsensitive) {
      final found = rawSource[key];
      if (found != null) return _stringifyValue(found);
      return value;
    }
    final targetLower = key.toLowerCase();
    for (final entry in rawSource.entries) {
      if (entry.key.toLowerCase() == targetLower && entry.value != null) {
        return _stringifyValue(entry.value);
      }
    }
    return value;
  }

  static String _stringifyValue(dynamic value) {
    if (value is List) return value.join(', ');
    return '$value';
  }

  static dynamic _parseAndRestoreBody({
    required dynamic editedBody,
    required dynamic rawBody,
    required String mask,
  }) {
    if (editedBody == null) return null;

    dynamic parsedEdited = editedBody;
    if (editedBody is String) {
      final trimmed = editedBody.trim();
      if (trimmed.isEmpty) return null;
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        try {
          parsedEdited = jsonDecode(trimmed);
        } catch (_) {
          return editedBody;
        }
      } else {
        return editedBody;
      }
    }

    dynamic parsedRaw = rawBody;
    if (rawBody is String) {
      final trimmedRaw = rawBody.trim();
      if (trimmedRaw.startsWith('{') || trimmedRaw.startsWith('[')) {
        try {
          parsedRaw = jsonDecode(trimmedRaw);
        } catch (_) {}
      }
    }

    if (parsedEdited is Map || parsedEdited is List) {
      return _restoreMaskedDynamic(parsedEdited, parsedRaw, mask, depth: 0);
    }
    return parsedEdited;
  }

  static dynamic _restoreMaskedDynamic(
    dynamic edited,
    dynamic raw,
    String mask, {
    required int depth,
  }) {
    if (depth > 16) return edited;
    if (edited == mask && raw != null) {
      return raw;
    }
    if (edited is Map && raw is Map) {
      final restored = <String, dynamic>{};
      edited.forEach((key, value) {
        final k = key.toString();
        final rawChild = raw.containsKey(k) ? raw[k] : null;
        restored[k] = _restoreMaskedDynamic(
          value,
          rawChild,
          mask,
          depth: depth + 1,
        );
      });
      return restored;
    }
    if (edited is List && raw is List) {
      final restored = <dynamic>[];
      for (var i = 0; i < edited.length; i++) {
        final rawChild = i < raw.length ? raw[i] : null;
        restored.add(
          _restoreMaskedDynamic(
            edited[i],
            rawChild,
            mask,
            depth: depth + 1,
          ),
        );
      }
      return restored;
    }
    return edited;
  }
}

class _ResolvedDispatch {
  const _ResolvedDispatch({this.spec, this.error});

  final ReplayRequestSpec? spec;
  final String? error;
}
