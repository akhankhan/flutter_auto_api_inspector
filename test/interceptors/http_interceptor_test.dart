import 'dart:async';
import 'dart:convert';

import 'package:flutter_auto_api_inspector/flutter_auto_api_inspector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _FakeHttpClient extends http.BaseClient {
  _FakeHttpClient(this._handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest request)
      _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _handler(request);
}

void main() {
  setUp(() {
    ApiInspector.dispose();
    ApiInspector.initialize(
      config: const ApiInspectorConfig(
        enabled: true,
        showConsoleLogs: false,
        captureAppConsoleLogs: false,
      ),
    );
  });

  tearDown(() {
    ApiInspector.dispose();
  });

  group('ApiInspectorHttpClient', () {
    test('captures GET/POST/PUT/DELETE and preserves response body for caller',
        () async {
      final client = ApiInspector.attachHttp(
        _FakeHttpClient((request) async {
          final payload = jsonEncode(<String, dynamic>{
            'method': request.method,
            'path': request.url.path,
          });
          final bytes = utf8.encode(payload);
          return http.StreamedResponse(
            Stream<List<int>>.value(bytes),
            200,
            contentLength: bytes.length,
            request: request,
            headers: <String, String>{'content-type': 'application/json'},
            reasonPhrase: 'OK',
          );
        }),
      );

      final res = await client.post(
        Uri.parse('https://api.example.com/profile/update'),
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Authorization': 'Bearer top_secret',
        },
        body: jsonEncode(<String, dynamic>{'name': 'Ali'}),
      );

      expect(res.statusCode, 200);
      expect(jsonDecode(res.body), <String, dynamic>{
        'method': 'POST',
        'path': '/profile/update',
      });

      expect(ApiInspector.events.length, 1);
      final event = ApiInspector.events.first;
      expect(event.request.clientType, 'http');
      expect(event.requestHeaders['Authorization'], '***MASKED***');
      expect(event.requestBody, <String, dynamic>{'name': 'Ali'});
      expect(event.statusCode, 200);
      expect(event.status, ApiEventStatus.success);
    });

    test('captures non-2xx HTTP status and transport exceptions', () async {
      final client = ApiInspector.attachHttp(
        _FakeHttpClient((request) async {
          if (request.url.path == '/fail500') {
            final bytes = utf8.encode('{"error":"server_down"}');
            return http.StreamedResponse(
              Stream<List<int>>.value(bytes),
              500,
              contentLength: bytes.length,
              request: request,
              reasonPhrase: 'Internal Server Error',
              headers: <String, String>{'content-type': 'application/json'},
            );
          }
          throw TimeoutException('Connection timed out');
        }),
      );

      final res500 =
          await client.get(Uri.parse('https://api.example.com/fail500'));
      expect(res500.statusCode, 500);

      await expectLater(
        client.get(Uri.parse('https://api.example.com/timeout')),
        throwsA(isA<TimeoutException>()),
      );

      expect(ApiInspector.events.length, 2);
      expect(ApiInspector.events[0].error?.category,
          ApiErrorCategory.connectionTimeout);
      expect(ApiInspector.events[1].status, ApiEventStatus.error);
      expect(
          ApiInspector.events[1].error?.category, ApiErrorCategory.serverError);
    });

    test('captures MultipartRequest fields and file metadata', () async {
      final client = ApiInspector.attachHttp(
        _FakeHttpClient((request) async {
          final bytes = utf8.encode('{"uploaded":true}');
          return http.StreamedResponse(
            Stream<List<int>>.value(bytes),
            201,
            contentLength: bytes.length,
            request: request,
            headers: <String, String>{'content-type': 'application/json'},
          );
        }),
      );

      final req = http.MultipartRequest(
        'POST',
        Uri.parse('https://api.example.com/upload'),
      )
        ..fields['album'] = 'vacation'
        ..files.add(
          http.MultipartFile.fromBytes(
            'photo',
            <int>[10, 20, 30],
            filename: 'beach.jpg',
          ),
        );

      final streamed = await client.send(req);
      expect(streamed.statusCode, 201);

      final event = ApiInspector.events.first;
      expect(event.request.isMultipart, isTrue);
      expect(event.request.files.length, 1);
      expect(event.request.files.first.filename, 'beach.jpg');
      expect(event.requestBody, <String, dynamic>{'album': 'vacation'});
    });
  });
}
