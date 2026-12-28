import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_auto_api_inspector/flutter_auto_api_inspector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _LiveCountAdapter implements HttpClientAdapter {
  int liveCalls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    liveCalls++;
    return ResponseBody.fromString(
      jsonEncode(<String, dynamic>{'live': true, 'calls': liveCalls}),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUp(() {
    ApiInspector.dispose();
  });

  tearDown(() {
    ApiInspector.dispose();
  });

  group('API Mocking & Chaos Mode (Dio + package:http)', () {
    test('Dio intercepts Force 401, Custom JSON, Offline, and Delay rules',
        () async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
          enableMocking: true,
        ),
      );

      final adapter = _LiveCountAdapter();
      final dio = ApiInspector.createDio(
        BaseOptions(baseUrl: 'https://api.example.com'),
      );
      dio.httpClientAdapter = adapter;

      // 1) Custom JSON mock short-circuits live network call
      ApiInspector.addMockRule(
        MockRule.json(
          id: 'r_json',
          urlPattern: '/api/orders',
          body: const <String, dynamic>{'mocked': true, 'items': <dynamic>[]},
        ),
      );
      final res = await dio.get<dynamic>('/api/orders');
      expect(adapter.liveCalls, 0);
      expect(res.statusCode, 200);
      expect((res.data as Map<String, dynamic>)['mocked'], isTrue);
      expect(ApiInspector.events.first.isMocked, isTrue);
      expect(ApiInspector.events.first.mockInfo!.summaryBadge, 'MOCK 200');

      // 2) Force 401 Chaos rule rejects with DioException.badResponse
      ApiInspector.addMockRule(
        MockRule.forceStatus(
          id: 'r_json',
          urlPattern: '/api/orders',
          statusCode: 401,
        ),
      );
      await expectLater(
        () => dio.get<dynamic>('/api/orders'),
        throwsA(
          isA<DioException>()
              .having((e) => e.response?.statusCode, 'code', 401),
        ),
      );
      expect(adapter.liveCalls, 0);
      expect(ApiInspector.events.first.statusCode, 401);
      expect(ApiInspector.events.first.mockInfo!.summaryBadge, 'CHAOS 401');

      // 3) Force Offline Chaos rule rejects with connectionError
      ApiInspector.addMockRule(
        MockRule.offline(id: 'r_json', urlPattern: '/api/orders'),
      );
      await expectLater(
        () => dio.get<dynamic>('/api/orders'),
        throwsA(
          isA<DioException>().having(
            (e) => e.type,
            'type',
            DioExceptionType.connectionError,
          ),
        ),
      );
      expect(adapter.liveCalls, 0);
      expect(ApiInspector.events.first.mockInfo!.summaryBadge, 'CHAOS OFFLINE');

      // 4) Delay-only rule sleeps then forwards to real adapter
      ApiInspector.addMockRule(
        MockRule.delay(
          id: 'r_json',
          urlPattern: '/api/orders',
          delay: const Duration(milliseconds: 40),
        ),
      );
      final liveRes = await dio.get<dynamic>('/api/orders');
      expect(adapter.liveCalls, 1);
      expect((liveRes.data as Map<String, dynamic>)['live'], isTrue);
      expect(ApiInspector.events.first.isMocked, isTrue);
      expect(
          ApiInspector.events.first.mockInfo!.summaryBadge, contains('DELAY'));
    });

    test(
        'package:http intercepts Custom 500 and Offline rules & obeys enabled=false',
        () async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
          enableMocking: true,
        ),
      );

      var realHttpCalls = 0;
      final client = ApiInspector.attachHttp(
        MockClient((req) async {
          realHttpCalls++;
          return http.Response('{"real":true}', 200);
        }),
      );

      ApiInspector.addMockRule(
        MockRule.forceStatus(
          id: 'h1',
          urlPattern: '/api/profile',
          statusCode: 500,
        ),
      );
      final res500 =
          await client.get(Uri.parse('https://api.example.com/api/profile'));
      expect(res500.statusCode, 500);
      expect(realHttpCalls, 0);
      expect(ApiInspector.events.first.isMocked, isTrue);

      ApiInspector.addMockRule(
        MockRule.offline(id: 'h1', urlPattern: '/api/profile'),
      );
      await expectLater(
        () => client.get(Uri.parse('https://api.example.com/api/profile')),
        throwsA(isA<http.ClientException>()),
      );
      expect(realHttpCalls, 0);

      // Disable all rules -> real network resumes immediately
      ApiInspector.disableAllMockRules();
      final realRes =
          await client.get(Uri.parse('https://api.example.com/api/profile'));
      expect(realRes.statusCode, 200);
      expect(realHttpCalls, 1);
    });

    testWidgets(
        'Mocks tab and 1-tap Mock button create & disable Chaos rules in UI',
        (WidgetTester tester) async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );

      final id = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/orders',
        method: 'GET',
      )!;
      ApiInspector.eventManager.recordResponse(
        eventId: id,
        statusCode: 200,
        body: const <String, dynamic>{'ok': true},
      );

      await tester.pumpWidget(
        const MaterialApp(
          builder: ApiInspector.builder,
          home: Scaffold(body: Text('Mock Host')),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('API'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Requests'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('/api/orders'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Mock'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mock'));
      await tester.pumpAndSettle();

      expect(find.text('New Mock / Chaos Rule'), findsOneWidget);
      await tester.tap(find.text('Force 401'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save & Enable'));
      await tester.pumpAndSettle();

      expect(ApiInspector.mockService.activeRuleCount, 1);
      expect(find.text('1 Mock / Chaos rule active'), findsOneWidget);

      await tester.tap(find.text('Disable All'));
      await tester.pumpAndSettle();
      expect(ApiInspector.mockService.activeRuleCount, 0);

      // Settle transient feedback timer cleanly.
      await tester.pump(const Duration(seconds: 3));
    });
  });
}
