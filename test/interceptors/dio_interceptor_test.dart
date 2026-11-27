import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_auto_api_inspector/flutter_auto_api_inspector.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeDioAdapter implements HttpClientAdapter {
  _FakeDioAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      _handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body, {String statusMessage = 'OK'}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    statusMessage: statusMessage,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>['application/json'],
    },
  );
}

void main() {
  setUp(() {
    ApiInspector.dispose();
    ApiInspector.initialize(
      config: const ApiInspectorConfig(
        enabled: true,
        showConsoleLogs: false,
        captureAppConsoleLogs: false,
        slowRequestThreshold: Duration(milliseconds: 120),
        maxBodyBytes: 256,
      ),
    );
  });

  tearDown(() {
    ApiInspector.dispose();
  });

  group('ApiInspectorDioInterceptor', () {
    test('captures GET, POST, PUT, DELETE requests and responses accurately',
        () async {
      final dio = ApiInspector.createDio(
        BaseOptions(baseUrl: 'https://api.example.com'),
      );
      dio.httpClientAdapter = _FakeDioAdapter((options) async {
        return _json(200, <String, dynamic>{
          'method': options.method,
          'path': options.path,
        });
      });

      await dio.get<dynamic>('/products');
      await dio
          .post<dynamic>('/products', data: <String, dynamic>{'name': 'Watch'});
      await dio.put<dynamic>('/products/1',
          data: <String, dynamic>{'name': 'Smart Watch'});
      await dio.delete<dynamic>('/products/1');

      expect(ApiInspector.events.length, 4);
      final methods = ApiInspector.events.map((e) => e.method).toList();
      expect(methods, <String>['DELETE', 'PUT', 'POST', 'GET']);
      expect(
        ApiInspector.events.firstWhere((e) => e.method == 'POST').requestBody,
        <String, dynamic>{'name': 'Watch'},
      );
      expect(
        ApiInspector.events.firstWhere((e) => e.method == 'PUT').requestBody,
        <String, dynamic>{'name': 'Smart Watch'},
      );
      expect(ApiInspector.events.every((e) => e.statusCode == 200), isTrue);
    });

    test('categorizes 401 Unauthorized, 500 Server Error, and Timeouts',
        () async {
      final dio = ApiInspector.createDio(
        BaseOptions(baseUrl: 'https://api.example.com'),
      );
      dio.httpClientAdapter = _FakeDioAdapter((options) async {
        if (options.path == '/unauth') {
          return _json(401, <String, dynamic>{'error': 'expired'},
              statusMessage: 'Unauthorized');
        }
        if (options.path == '/boom') {
          return _json(500, <String, dynamic>{'error': 'crash'},
              statusMessage: 'Internal Server Error');
        }
        if (options.path == '/timeout') {
          throw DioException.connectionTimeout(
            timeout: const Duration(seconds: 2),
            requestOptions: options,
          );
        }
        return _json(200, <String, dynamic>{'ok': true});
      });

      await expectLater(
          dio.get<dynamic>('/unauth'), throwsA(isA<DioException>()));
      await expectLater(
          dio.get<dynamic>('/boom'), throwsA(isA<DioException>()));
      await expectLater(
          dio.get<dynamic>('/timeout'), throwsA(isA<DioException>()));

      expect(ApiInspector.events.length, 3);
      final timeoutEvent = ApiInspector.events[0];
      final serverEvent = ApiInspector.events[1];
      final unauthEvent = ApiInspector.events[2];

      expect(unauthEvent.status, ApiEventStatus.error);
      expect(unauthEvent.statusCode, 401);
      expect(unauthEvent.error?.category, ApiErrorCategory.unauthorized);

      expect(serverEvent.status, ApiEventStatus.error);
      expect(serverEvent.statusCode, 500);
      expect(serverEvent.error?.category, ApiErrorCategory.serverError);

      expect(timeoutEvent.status, ApiEventStatus.error);
      expect(timeoutEvent.error?.category, ApiErrorCategory.connectionTimeout);
    });

    test(
        'tracks slow requests, concurrent calls, multipart files, and truncation',
        () async {
      final dio = ApiInspector.createDio(
        BaseOptions(baseUrl: 'https://api.example.com'),
      );
      dio.httpClientAdapter = _FakeDioAdapter((options) async {
        if (options.path == '/slow') {
          await Future<void>.delayed(const Duration(milliseconds: 160));
          return _json(200, <String, dynamic>{'slow': true});
        }
        if (options.path == '/large') {
          return _json(200, <String, dynamic>{
            'blob': List<String>.filled(400, 'X').join(),
          });
        }
        return _json(200, <String, dynamic>{'path': options.path});
      });

      await Future.wait<void>(<Future<void>>[
        dio.get<dynamic>('/slow'),
        dio.get<dynamic>('/fast1'),
        dio.get<dynamic>('/fast2'),
        dio.get<dynamic>('/large'),
      ]);

      final formData = FormData.fromMap(<String, dynamic>{
        'title': 'Avatar',
        'file': MultipartFile.fromBytes(
          Uint8List.fromList(<int>[1, 2, 3, 4]),
          filename: 'photo.png',
        ),
      });
      await dio.post<dynamic>('/upload', data: formData);

      expect(ApiInspector.events.length, 5);
      final slowEvent =
          ApiInspector.events.firstWhere((e) => e.url.endsWith('/slow'));
      expect(
          slowEvent.isSlow(ApiInspector.config.slowRequestThreshold), isTrue);

      final largeEvent =
          ApiInspector.events.firstWhere((e) => e.url.endsWith('/large'));
      expect(largeEvent.response?.isTruncated, isTrue);

      final uploadEvent =
          ApiInspector.events.firstWhere((e) => e.url.endsWith('/upload'));
      expect(uploadEvent.request.isMultipart, isTrue);
      expect(uploadEvent.request.files.length, 1);
      expect(uploadEvent.request.files.first.filename, 'photo.png');
    });

    test('attachDio is idempotent and does not duplicate interceptors', () {
      final dio = Dio();
      ApiInspector.attachDio(dio);
      ApiInspector.attachDio(dio);
      final count =
          dio.interceptors.whereType<ApiInspectorDioInterceptor>().length;
      expect(count, 1);
    });
  });
}
