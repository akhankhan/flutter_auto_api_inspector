import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_auto_api_inspector/flutter_auto_api_inspector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _ChunkedSlowStreamHttpClient extends http.BaseClient {
  _ChunkedSlowStreamHttpClient(this._bodyController);

  final StreamController<List<int>> _bodyController;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      _bodyController.stream,
      200,
      request: request,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }
}

void main() {
  setUp(() {
    ApiInspector.dispose();
  });

  tearDown(() {
    ApiInspector.dispose();
  });

  group('Performance & Zero-Jank Verification', () {
    test(
      'ApiInspectorHttpClient.send() resolves headers immediately without waiting for body stream',
      () async {
        ApiInspector.initialize(
          config: const ApiInspectorConfig(
            enabled: true,
            showConsoleLogs: false,
            captureAppConsoleLogs: false,
          ),
        );

        final controller = StreamController<List<int>>();
        final client =
            ApiInspector.attachHttp(_ChunkedSlowStreamHttpClient(controller));

        // send() MUST resolve immediately even before any body chunk is emitted!
        final streamedResponse = await client
            .send(http.Request('GET', Uri.parse('https://api.example.com/big')))
            .timeout(const Duration(milliseconds: 200));

        expect(streamedResponse.statusCode, 200);
        expect(ApiInspector.events.first.isPending, isTrue);

        // Attach stream consumer first, then stream chunks & close
        final fullResponseFuture = http.Response.fromStream(streamedResponse);
        controller.add(utf8.encode('{"status":true,'));
        await Future<void>.delayed(const Duration(milliseconds: 10));
        controller.add(utf8.encode('"count":2}'));
        await controller.close();

        final fullResponse = await fullResponseFuture;
        expect(jsonDecode(fullResponse.body), <String, dynamic>{
          'status': true,
          'count': 2,
        });
        expect(ApiInspector.events.first.isSuccess, isTrue);
        expect(ApiInspector.events.first.statusCode, 200);
      },
    );

    test(
      'sanitizes and logs a 1,500-record dashboard payload rapidly without blocking',
      () {
        final sink = <String>[];
        ApiInspector.initialize(
          config: const ApiInspectorConfig(
            enabled: true,
            showConsoleLogs: true,
            captureAppConsoleLogs: false,
            maxBodyBytes: 512 * 1024,
          ),
          consoleOutputSink: sink.add,
        );

        final largePayload = <String, dynamic>{
          'status': true,
          'data': List<Map<String, dynamic>>.generate(
            1500,
            (i) => <String, dynamic>{
              'id': i,
              'name': 'User $i',
              'company_name': 'Company $i LLC',
              'email': 'user$i@example.com',
              'access_token': 'secret_token_$i',
              'type': (i % 4) + 1,
            },
          ),
        };

        final sw = Stopwatch()..start();
        final id = ApiInspector.eventManager.recordRequestStart(
          url: 'https://api.example.com/super-admin/users',
          method: 'GET',
        );
        ApiInspector.eventManager.recordResponse(
          eventId: id,
          statusCode: 200,
          body: largePayload,
        );
        sw.stop();

        // Should complete in well under 250ms even in unoptimized test VM
        expect(sw.elapsedMilliseconds, lessThan(250));
        expect(ApiInspector.events.first.isSuccess, isTrue);
        expect(sink.last, isNot(contains('secret_token_0')));
      },
    );

    testWidgets(
      'debugPrint inside widget build() never causes markNeedsBuild error and large JSON tree renders smoothly',
      (WidgetTester tester) async {
        ApiInspector.initialize(
          config: const ApiInspectorConfig(
            enabled: true,
            showConsoleLogs: true,
            captureAppConsoleLogs: true,
          ),
          consoleOutputSink: (_) {},
        );

        final id = ApiInspector.eventManager.recordRequestStart(
          url: 'https://api.example.com/users',
          method: 'GET',
        );
        ApiInspector.eventManager.recordResponse(
          eventId: id,
          statusCode: 200,
          body: <String, dynamic>{
            'users': List<Map<String, dynamic>>.generate(
              250,
              (i) => <String, dynamic>{'id': i, 'name': 'Member $i'},
            ),
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            builder: ApiInspector.builder,
            home: Builder(
              builder: (context) {
                // Intentionally log during widget build() to verify frame-safe
                // deferred notifications never trigger markNeedsBuild errors!
                ApiInspector.log('Building host screen');
                return const Scaffold(body: Text('Host Ready'));
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Host Ready'), findsOneWidget);

        // Open Inspector and view the 250-item JSON response without jank
        await tester.tap(find.text('API'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Requests'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('/users'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Response'));
        await tester.pumpAndSettle();

        expect(find.textContaining('"users"'), findsOneWidget);
      },
    );
  });
}
