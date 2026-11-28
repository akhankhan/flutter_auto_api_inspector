import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../services/api_event_manager.dart';

HttpOverrides? _previousOverrides;
bool _installed = false;

/// Installs a global `dart:io` [HttpOverrides] wrapper on Android, iOS, and
/// Desktop platforms to capture unattached `dart:io` / `http` calls automatically.
void installPlatformHttpOverrides(ApiEventManager eventManager) {
  if (_installed) return;
  _previousOverrides = HttpOverrides.current;
  HttpOverrides.global = _ApiInspectorHttpOverrides(
    eventManager: eventManager,
    delegate: _previousOverrides,
  );
  _installed = true;
}

/// Restores the previous global [HttpOverrides].
void uninstallPlatformHttpOverrides() {
  if (!_installed) return;
  HttpOverrides.global = _previousOverrides;
  _previousOverrides = null;
  _installed = false;
}

bool get isPlatformHttpOverridesInstalled => _installed;

class _ApiInspectorHttpOverrides extends HttpOverrides {
  _ApiInspectorHttpOverrides({
    required this.eventManager,
    this.delegate,
  });

  final ApiEventManager eventManager;
  final HttpOverrides? delegate;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final inner = delegate != null
        ? delegate!.createHttpClient(context)
        : super.createHttpClient(context);
    return _InspectorIoHttpClient(inner, eventManager);
  }
}

class _InspectorIoHttpClient implements HttpClient {
  _InspectorIoHttpClient(this._inner, this._eventManager);

  final HttpClient _inner;
  final ApiEventManager _eventManager;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final callerStack = StackTrace.current;
    final request = await _inner.openUrl(method, url);
    return _InspectorIoHttpClientRequest(
      request,
      method,
      url,
      _eventManager,
      callerStack,
    );
  }

  @override
  Future<HttpClientRequest> open(
    String method,
    String host,
    int port,
    String path,
  ) async {
    final callerStack = StackTrace.current;
    final request = await _inner.open(method, host, port, path);
    final uri = Uri(scheme: 'http', host: host, port: port, path: path);
    return _InspectorIoHttpClientRequest(
      request,
      method,
      uri,
      _eventManager,
      callerStack,
    );
  }

  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      open('GET', host, port, path);

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      open('POST', host, port, path);

  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);

  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      open('PUT', host, port, path);

  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);

  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      open('DELETE', host, port, path);

  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);

  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      open('PATCH', host, port, path);

  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);

  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      open('HEAD', host, port, path);

  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('HEAD', url);

  @override
  bool get autoUncompress => _inner.autoUncompress;
  @override
  set autoUncompress(bool value) => _inner.autoUncompress = value;

  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;
  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;

  @override
  Duration get idleTimeout => _inner.idleTimeout;
  @override
  set idleTimeout(Duration value) => _inner.idleTimeout = value;

  @override
  int? get maxConnectionsPerHost => _inner.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? value) => _inner.maxConnectionsPerHost = value;

  @override
  String? get userAgent => _inner.userAgent;
  @override
  set userAgent(String? value) => _inner.userAgent = value;

  @override
  set authenticate(
    Future<bool> Function(Uri url, String scheme, String? realm)? f,
  ) =>
      _inner.authenticate = f;

  @override
  set authenticateProxy(
    Future<bool> Function(String host, int port, String scheme, String? realm)?
        f,
  ) =>
      _inner.authenticateProxy = f;

  @override
  set badCertificateCallback(
    bool Function(X509Certificate cert, String host, int port)? callback,
  ) =>
      _inner.badCertificateCallback = callback;

  @override
  set connectionFactory(
    Future<ConnectionTask<Socket>> Function(
      Uri url,
      String? proxyHost,
      int? proxyPort,
    )? f,
  ) =>
      _inner.connectionFactory = f;

  @override
  set findProxy(String Function(Uri url)? f) => _inner.findProxy = f;

  @override
  set keyLog(void Function(String line)? callback) => _inner.keyLog = callback;

  @override
  void addCredentials(
    Uri url,
    String realm,
    HttpClientCredentials credentials,
  ) =>
      _inner.addCredentials(url, realm, credentials);

  @override
  void addProxyCredentials(
    String host,
    int port,
    String realm,
    HttpClientCredentials credentials,
  ) =>
      _inner.addProxyCredentials(host, port, realm, credentials);

  @override
  void close({bool force = false}) => _inner.close(force: force);
}

class _InspectorIoHttpClientRequest implements HttpClientRequest {
  _InspectorIoHttpClientRequest(
    this._inner,
    this._method,
    this._uri,
    this._eventManager,
    this._sourceStackTrace,
  );

  final HttpClientRequest _inner;
  final String _method;
  final Uri _uri;
  final ApiEventManager _eventManager;
  final StackTrace _sourceStackTrace;
  final List<int> _bodyBuffer = <int>[];
  bool _bodyOverflow = false;

  void _captureBytes(List<int> data) {
    if (_bodyOverflow) return;
    final limit = _eventManager.config.maxBodyBytes;
    if (_bodyBuffer.length + data.length > limit) {
      _bodyOverflow = true;
      return;
    }
    _bodyBuffer.addAll(data);
  }

  /// Avoids duplicate events if the exact same request is already being
  /// tracked by the Dio or package:http interceptor.
  bool _isAlreadyTrackedByHigherAdapter() {
    final now = DateTime.now();
    final targetUrl = _eventManager.filter.maskUrl(_uri.toString());
    final targetMethod = _method.toUpperCase();
    for (final event in _eventManager.storage.events.take(15)) {
      if (event.isPending &&
          (event.request.clientType == 'dio' ||
              event.request.clientType == 'http') &&
          event.method == targetMethod &&
          event.url == targetUrl &&
          now.difference(event.timestamp).inMilliseconds.abs() < 2000) {
        return true;
      }
    }
    return false;
  }

  @override
  Future<HttpClientResponse> close() async {
    String? eventId;
    final skip = _isAlreadyTrackedByHigherAdapter();

    if (!skip) {
      final headersMap = <String, dynamic>{};
      _inner.headers.forEach((name, values) {
        headersMap[name] = values.length == 1 ? values.first : values;
      });

      dynamic body;
      if (_bodyBuffer.isNotEmpty) {
        try {
          body = utf8.decode(_bodyBuffer);
        } catch (_) {
          body = _bodyBuffer;
        }
      } else if (_bodyOverflow) {
        body = '<Large request body exceeded capture limit>';
      }

      eventId = _eventManager.recordRequestStart(
        url: _uri.toString(),
        method: _method,
        headers: headersMap,
        queryParameters: _uri.queryParameters,
        body: body,
        sizeBytes: _bodyBuffer.isNotEmpty ? _bodyBuffer.length : null,
        clientType: 'dart:io',
        sourceStackTrace: _sourceStackTrace,
        fallbackStackTrace: StackTrace.current,
      );
    }

    try {
      final response = await _inner.close();
      if (eventId == null) return response;

      final resHeaders = <String, dynamic>{};
      response.headers.forEach((name, values) {
        resHeaders[name] = values.length == 1 ? values.first : values;
      });

      return _InspectorIoHttpClientResponse(
        response,
        eventId: eventId,
        headersMap: resHeaders,
        eventManager: _eventManager,
      );
    } catch (error, stackTrace) {
      _eventManager.recordError(
        eventId: eventId,
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  @override
  void add(List<int> data) {
    _captureBytes(data);
    _inner.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _inner.addError(error, stackTrace);

  @override
  Future<dynamic> addStream(Stream<List<int>> stream) {
    final mapped = stream.map((chunk) {
      _captureBytes(chunk);
      return chunk;
    });
    return _inner.addStream(mapped);
  }

  @override
  void write(Object? object) {
    final text = '$object';
    _captureBytes(encoding.encode(text));
    _inner.write(object);
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {
    final text = objects.join(separator);
    _captureBytes(encoding.encode(text));
    _inner.writeAll(objects, separator);
  }

  @override
  void writeCharCode(int charCode) {
    _captureBytes(<int>[charCode]);
    _inner.writeCharCode(charCode);
  }

  @override
  void writeln([Object? object = '']) {
    final text = '$object\n';
    _captureBytes(encoding.encode(text));
    _inner.writeln(object);
  }

  @override
  void abort([Object? exception, StackTrace? stackTrace]) =>
      _inner.abort(exception, stackTrace);

  @override
  bool get bufferOutput => _inner.bufferOutput;
  @override
  set bufferOutput(bool value) => _inner.bufferOutput = value;

  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;

  @override
  int get contentLength => _inner.contentLength;
  @override
  set contentLength(int value) => _inner.contentLength = value;

  @override
  List<Cookie> get cookies => _inner.cookies;

  @override
  Future<HttpClientResponse> get done => _inner.done;

  @override
  Encoding get encoding => _inner.encoding;
  @override
  set encoding(Encoding value) => _inner.encoding = value;

  @override
  Future<dynamic> flush() => _inner.flush();

  @override
  bool get followRedirects => _inner.followRedirects;
  @override
  set followRedirects(bool value) => _inner.followRedirects = value;

  @override
  HttpHeaders get headers => _inner.headers;

  @override
  int get maxRedirects => _inner.maxRedirects;
  @override
  set maxRedirects(int value) => _inner.maxRedirects = value;

  @override
  String get method => _inner.method;

  @override
  bool get persistentConnection => _inner.persistentConnection;
  @override
  set persistentConnection(bool value) => _inner.persistentConnection = value;

  @override
  Uri get uri => _inner.uri;
}

class _InspectorIoHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _InspectorIoHttpClientResponse(
    this._inner, {
    required this.eventId,
    required this.headersMap,
    required this.eventManager,
  });

  final HttpClientResponse _inner;
  final String eventId;
  final Map<String, dynamic> headersMap;
  final ApiEventManager eventManager;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final buffer = <int>[];
    var totalBytes = 0;
    var overflow = false;
    final limit = eventManager.config.maxBodyBytes;

    return _inner.listen(
      (chunk) {
        totalBytes += chunk.length;
        if (!overflow) {
          if (buffer.length + chunk.length <= limit) {
            buffer.addAll(chunk);
          } else {
            overflow = true;
          }
        }
        onData?.call(chunk);
      },
      onError: (Object error, StackTrace stackTrace) {
        eventManager.recordError(
          eventId: eventId,
          error: error,
          stackTrace: stackTrace,
          statusCode: _inner.statusCode,
          statusMessage: _inner.reasonPhrase,
          responseHeaders: headersMap,
        );
        if (onError is void Function(Object, StackTrace)) {
          onError(error, stackTrace);
        } else if (onError is void Function(Object)) {
          onError(error);
        }
      },
      onDone: () {
        dynamic body;
        if (overflow) {
          body = '<Response exceeded capture limit ($totalBytes bytes)>';
        } else if (buffer.isNotEmpty) {
          try {
            body = utf8.decode(buffer);
          } catch (_) {
            body = buffer;
          }
        }
        eventManager.recordResponse(
          eventId: eventId,
          statusCode: _inner.statusCode,
          statusMessage: _inner.reasonPhrase,
          headers: headersMap,
          body: body,
          contentType: _inner.headers.contentType?.toString(),
          sizeBytes: totalBytes,
        );
        onDone?.call();
      },
      cancelOnError: cancelOnError,
    );
  }

  @override
  X509Certificate? get certificate => _inner.certificate;
  @override
  HttpClientResponseCompressionState get compressionState =>
      _inner.compressionState;
  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;
  @override
  int get contentLength => _inner.contentLength;
  @override
  List<Cookie> get cookies => _inner.cookies;
  @override
  Future<Socket> detachSocket() => _inner.detachSocket();
  @override
  HttpHeaders get headers => _inner.headers;
  @override
  bool get isRedirect => _inner.isRedirect;
  @override
  bool get persistentConnection => _inner.persistentConnection;
  @override
  String get reasonPhrase => _inner.reasonPhrase;
  @override
  Future<HttpClientResponse> redirect([
    String? method,
    Uri? url,
    bool? followLoops,
  ]) =>
      _inner.redirect(method, url, followLoops);
  @override
  List<RedirectInfo> get redirects => _inner.redirects;
  @override
  int get statusCode => _inner.statusCode;
}
