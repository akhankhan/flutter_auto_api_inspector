import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_auto_api_inspector/flutter_auto_api_inspector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _RecordingDioAdapter implements HttpClientAdapter {
  final List<RequestOptions> recordedRequests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    recordedRequests.add(options);
    final payload = jsonEncode(<String, dynamic>{
      'method': options.method,
      'url': options.uri.toString(),
      'echoAuth': options.headers['Authorization'],
      'echoCustom': options.headers['X-Test-Header'],
      'echoBody': options.data,
    });
    return ResponseBody.fromString(
      payload,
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

  group('RequestReplayService (1-Tap Replay & Edit & Replay)', () {
    test(
        '1-tap Replay via Dio preserves masked auth secret, records new event, and works while paused',
        () async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );

      final adapter = _RecordingDioAdapter();
      final dio = ApiInspector.createDio(
        BaseOptions(baseUrl: 'https://api.example.com'),
      );
      dio.httpClientAdapter = adapter;

      ApiInspector.setCurrentScreen('OrdersScreen');
      await dio.post<dynamic>(
        '/api/orders',
        queryParameters: <String, dynamic>{'region': 'us'},
        data: <String, dynamic>{'item': 'keyboard', 'password': 'secret-123'},
        options: Options(
          headers: <String, dynamic>{
            'Authorization': 'Bearer real-jwt-token',
            'X-Test-Header': 'v1',
          },
        ),
      );

      expect(ApiInspector.events.length, 1);
      final original = ApiInspector.events.first;
      expect(original.requestHeaders['Authorization'], '***MASKED***');
      expect(
        (original.requestBody as Map<String, dynamic>)['password'],
        '***MASKED***',
      );

      // Pause background monitoring — manual replay must STILL record!
      ApiInspector.pause();

      final replayResult = await ApiInspector.replayEvent(original);
      expect(replayResult.success, isTrue);
      expect(replayResult.statusCode, 200);
      expect(replayResult.eventId, isNotNull);

      expect(adapter.recordedRequests.length, 2);
      final replayedReq = adapter.recordedRequests.last;
      expect(replayedReq.headers['Authorization'], 'Bearer real-jwt-token');
      expect(replayedReq.headers['X-Test-Header'], 'v1');
      expect(replayedReq.uri.toString(),
          'https://api.example.com/api/orders?region=us');

      // Stored replayed event must still keep secrets masked in UI/storage!
      final replayedEvent =
          ApiInspector.storage.getEventById(replayResult.eventId!)!;
      expect(replayedEvent.isReplayed, isTrue);
      expect(replayedEvent.replayedFromEventId, original.id);
      expect(replayedEvent.isDuplicate, isFalse);
      expect(replayedEvent.screenName, 'OrdersScreen');
      expect(replayedEvent.requestHeaders['Authorization'], '***MASKED***');
    });

    test(
        'Edit & Replay restores unchanged masked headers/body fields while honoring edits',
        () async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );

      final adapter = _RecordingDioAdapter();
      final dio = ApiInspector.createDio(
        BaseOptions(baseUrl: 'https://api.example.com'),
      );
      dio.httpClientAdapter = adapter;

      await dio.post<dynamic>(
        '/api/login',
        data: <String, dynamic>{
          'email': 'dev@example.com',
          'password': 'real-password-99',
        },
        options: Options(
          headers: <String, dynamic>{
            'Authorization': 'Bearer original-secret',
            'X-Test-Header': 'before',
          },
        ),
      );

      final original = ApiInspector.events.first;
      final editable = ApiInspector.replayService.buildEditableSpec(original);
      // Editable spec must NEVER expose raw secrets!
      expect(editable.headers['Authorization'], '***MASKED***');
      expect(editable.body.toString(), contains('***MASKED***'));
      expect(editable.body.toString(), isNot(contains('real-password-99')));

      // Leave Authorization & password masked, edit email + header + query param + method
      final edited = editable.copyWith(
        method: 'PUT',
        headers: <String, String>{
          ...editable.headers,
          'X-Test-Header': 'after-edit',
        },
        queryParameters: const <String, String>{'dryRun': 'true'},
        body: jsonEncode(<String, dynamic>{
          'email': 'qa@example.com',
          'password': '***MASKED***',
        }),
      );

      final result = await ApiInspector.replayEvent(
        original,
        overrideSpec: edited,
      );
      expect(result.success, isTrue);

      final dispatched = adapter.recordedRequests.last;
      expect(dispatched.method, 'PUT');
      expect(dispatched.uri.queryParameters['dryRun'], 'true');
      expect(dispatched.headers['Authorization'], 'Bearer original-secret');
      expect(dispatched.headers['X-Test-Header'], 'after-edit');
      expect(
        (dispatched.data as Map<String, dynamic>)['email'],
        'qa@example.com',
      );
      expect(
        (dispatched.data as Map<String, dynamic>)['password'],
        'real-password-99',
      );
    });

    test('replays package:http calls through original attached http.Client',
        () async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );

      final receivedUrls = <String>[];
      final receivedAuth = <String?>[];
      final mockClient = MockClient((request) async {
        receivedUrls.add(request.url.toString());
        receivedAuth.add(request.headers['authorization'] ??
            request.headers['Authorization']);
        return http.Response(
          jsonEncode(
              <String, dynamic>{'ok': true, 'count': receivedUrls.length}),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });

      final client = ApiInspector.attachHttp(mockClient);
      ApiInspector.setCurrentScreen('ProfileScreen');

      await client.get(
        Uri.parse('https://api.example.com/api/profile?tab=bio'),
        headers: const <String, String>{'Authorization': 'Bearer http-token'},
      );

      final original = ApiInspector.events.first;
      final res = await ApiInspector.replayEvent(original);

      expect(res.success, isTrue);
      expect(res.statusCode, 200);
      expect(res.eventId, isNotNull);
      expect(receivedUrls.length, 2);
      expect(receivedAuth.last, 'Bearer http-token');

      final replayedEvent = ApiInspector.storage.getEventById(res.eventId!)!;
      expect(replayedEvent.isReplayed, isTrue);
      expect(replayedEvent.replayedFromEventId, original.id);
      expect(replayedEvent.screenName, 'ProfileScreen');
      expect(
        (replayedEvent.responseBody as Map<String, dynamic>)['count'],
        2,
      );
    });

    test('validates invalid URLs gracefully without throwing', () async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );

      final id = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/test',
        method: 'GET',
      )!;
      final original = ApiInspector.storage.getEventById(id)!;

      final result = await ApiInspector.replayEvent(
        original,
        overrideSpec: const ReplayRequestSpec(
          method: 'GET',
          url: 'not-a-valid-url',
        ),
      );
      expect(result.success, isFalse);
      expect(result.errorMessage, contains('http://'));
    });
  });

  group('Dashboard UI: Duplicate Alerts + 1-Tap Replay + Edit & Replay Editor',
      () {
    testWidgets(
        'renders duplicate alert, filters duplicates, runs 1-tap Replay and Edit & Replay editor',
        (WidgetTester tester) async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
          enableDuplicateDetection: true,
          enableRequestReplay: true,
          duplicateWindow: Duration(seconds: 5),
        ),
      );

      final adapter = _RecordingDioAdapter();
      final dio = ApiInspector.createDio(
        BaseOptions(baseUrl: 'https://api.example.com'),
      );
      dio.httpClientAdapter = adapter;

      ApiInspector.setCurrentScreen('HomeScreen');
      await tester.runAsync(() async {
        await dio.get<dynamic>('/api/feed');
        await dio.get<dynamic>('/api/feed');
      });

      await tester.pumpWidget(
        const MaterialApp(
          builder: ApiInspector.builder,
          home: Scaffold(body: Center(child: Text('Demo Host'))),
        ),
      );
      await tester.pumpAndSettle();

      // Open Inspector Dashboard
      await tester.tap(find.text('API'));
      await tester.pumpAndSettle();

      // Dashboard shows Duplicates KPI & Duplicate Alert card
      expect(find.text('Duplicates'), findsOneWidget);
      expect(
          find.textContaining('DUPLICATE API CALLS DETECTED'), findsOneWidget);
      expect(find.text('2x Duplicate'), findsWidgets);

      // Tap "Inspect all" to jump to filtered duplicate requests
      await tester.tap(find.text('Inspect all'));
      await tester.pumpAndSettle();

      // Open the duplicate request details
      await tester.tap(find.text('/api/feed').first);
      await tester.pumpAndSettle();

      expect(
          find.textContaining('DUPLICATE API CALL DETECTED'), findsOneWidget);
      expect(find.text('Replay'), findsOneWidget);
      expect(find.text('Edit & Replay'), findsOneWidget);

      // 1-Tap Replay
      await tester.tap(find.text('Replay'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(adapter.recordedRequests.length, 3);
      expect(find.text('REPLAYED'), findsOneWidget);

      // Open Mini Postman Edit & Replay editor
      await tester.tap(find.text('Edit & Replay'));
      await tester.pumpAndSettle();

      expect(find.text('Edit & Replay Request'), findsOneWidget);
      expect(find.text('Send'), findsOneWidget);

      // Tap Send inside Mini Postman editor
      await tester.tap(find.text('Send'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(adapter.recordedRequests.length, 4);
      expect(find.text('Edit & Replay Request'), findsNothing);
      expect(find.text('REPLAYED'), findsOneWidget);

      // Let any transient feedback timer settle cleanly.
      await tester.pump(const Duration(seconds: 3));
    });
  });
}
