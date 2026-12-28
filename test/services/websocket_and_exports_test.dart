import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_auto_api_inspector/flutter_auto_api_inspector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    ApiInspector.dispose();
  });

  tearDown(() {
    ApiInspector.dispose();
  });

  group('QA Bug Report & HAR 1.2 Exporter', () {
    test('generates masked Markdown Bug Report and valid HAR 1.2 JSON', () {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );

      ApiInspector.setCurrentScreen('CheckoutScreen');
      final t0 = DateTime(2026, 12, 29, 10, 0, 0);
      final id = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/checkout?token=top_secret',
        method: 'POST',
        headers: const <String, dynamic>{
          'Authorization': 'Bearer super_secret_jwt',
          'Content-Type': 'application/json',
        },
        body: const <String, dynamic>{
          'orderId': 55,
          'password': 'my_password_123',
        },
        timestamp: t0,
      )!;
      ApiInspector.eventManager.recordResponse(
        eventId: id,
        statusCode: 500,
        statusMessage: 'Internal Server Error',
        body: const <String, dynamic>{'error': 'payment_timeout'},
        receivedAt: t0.add(const Duration(milliseconds: 420)),
      );

      final event = ApiInspector.storage.getEventById(id)!;

      // QA Bug Report checks
      final report = ApiInspector.generateBugReport(event);
      expect(report, contains('### API Issue Report'));
      expect(report, contains('POST /api/checkout'));
      expect(report, contains('CheckoutScreen'));
      expect(report, contains('500 Internal Server Error'));
      expect(report, contains('payment_timeout'));
      expect(report, contains('curl'));
      expect(report, contains('***MASKED***'));
      expect(report, isNot(contains('super_secret_jwt')));
      expect(report, isNot(contains('my_password_123')));
      expect(report, isNot(contains('top_secret')));

      // HAR 1.2 Export checks
      final harText = ApiInspector.exportHistoryAsHar();
      final decoded = jsonDecode(harText) as Map<String, dynamic>;
      final log = decoded['log'] as Map<String, dynamic>;
      expect(log['version'], '1.2');
      expect((log['creator'] as Map<String, dynamic>)['name'],
          'flutter_auto_api_inspector');

      final entries = log['entries'] as List<dynamic>;
      expect(entries.length, 1);
      final entry = entries.first as Map<String, dynamic>;
      expect(entry['time'], 420);
      expect((entry['request'] as Map<String, dynamic>)['method'], 'POST');
      expect((entry['response'] as Map<String, dynamic>)['status'], 500);
      expect(harText, isNot(contains('super_secret_jwt')));
      expect(harText, isNot(contains('my_password_123')));
    });
  });

  group('WebSocketTracker & Real-Time Traffic', () {
    test('tracks connect, send, receive, wrapStream, masking, error, and close',
        () async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );

      ApiInspector.setCurrentScreen('LiveOrdersScreen');
      final ws = ApiInspector.openWebSocketSession(
        'wss://rt.example.com/ws?token=secret_ws',
        headers: const <String, dynamic>{'Authorization': 'Bearer ws_jwt'},
      );
      ws.send(const <String, dynamic>{
        'event': 'subscribe',
        'password': 'hidden',
      });

      final controller = StreamController<dynamic>();
      final received = <dynamic>[];
      final sub = ws.wrapStream(controller.stream).listen(received.add);
      controller.add(const <String, dynamic>{
        'event': 'order:updated',
        'status': 'shipped',
      });
      await controller.close();
      await sub.cancel();

      final frames = ApiInspector.webSocketEvents;
      expect(frames.length, 4); // connected, sent, received, closed
      expect(frames.any((f) => f.type == WebSocketEventType.connected), isTrue);
      expect(frames.any((f) => f.type == WebSocketEventType.sent), isTrue);
      expect(frames.any((f) => f.type == WebSocketEventType.received), isTrue);
      expect(frames.any((f) => f.type == WebSocketEventType.closed), isTrue);

      final sent = frames.firstWhere((f) => f.isSent);
      expect(sent.eventName, 'subscribe');
      expect(sent.url, isNot(contains('secret_ws')));
      expect(Uri.parse(sent.url).queryParameters['token'], '***MASKED***');
      expect(
          (sent.payload as Map<String, dynamic>)['password'], '***MASKED***');

      final recv = frames.firstWhere((f) => f.isReceived);
      expect(recv.eventName, 'order:updated');
      expect(recv.screenName, 'LiveOrdersScreen');
    });
  });

  group(
      'Dashboard UI: Timeline Waterfall, Sockets Tab, Bug Report & HAR Export',
      () {
    testWidgets(
        'renders Timeline waterfall, Sockets frames, Bug Report chip, and Export HAR 1.2',
        (WidgetTester tester) async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );

      ApiInspector.setCurrentScreen('HomeScreen');
      final t0 = DateTime(2026, 12, 29, 10, 0, 0);
      final id1 = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/feed',
        method: 'GET',
        timestamp: t0,
      )!;
      final id2 = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/banners',
        method: 'GET',
        timestamp: t0.add(const Duration(milliseconds: 50)),
      )!;
      ApiInspector.eventManager.recordResponse(
        eventId: id1,
        statusCode: 200,
        receivedAt: t0.add(const Duration(milliseconds: 220)),
      );
      ApiInspector.eventManager.recordResponse(
        eventId: id2,
        statusCode: 200,
        receivedAt: t0.add(const Duration(milliseconds: 300)),
      );

      final ws = ApiInspector.openWebSocketSession('wss://rt.example.com/ws');
      ws.receive(
        const <String, dynamic>{'event': 'order:live', 'eta': 5},
        eventName: 'order:live',
      );

      await tester.pumpWidget(
        const MaterialApp(
          builder: ApiInspector.builder,
          home: Scaffold(body: Text('v1.5 Host')),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('API'));
      await tester.pumpAndSettle();

      // 1) Timeline (Waterfall) tab
      await tester.tap(find.text('Timeline'));
      await tester.pumpAndSettle();
      expect(find.text('Max Parallel: 2'), findsOneWidget);
      expect(find.text('/api/feed'), findsOneWidget);
      expect(find.text('/api/banners'), findsOneWidget);

      // Tap bar -> opens Request Details with Bug Report button
      await tester.tap(find.text('/api/feed'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Bug Report'));
      await tester.pumpAndSettle();
      expect(find.text('Bug Report'), findsOneWidget);

      // 2) Sockets tab
      await tester.tap(find.text('Sockets'));
      await tester.pumpAndSettle();
      expect(find.text('order:live'), findsOneWidget);
      await tester.tap(find.text('order:live'));
      await tester.pumpAndSettle();
      expect(find.text('FRAME PAYLOAD'), findsOneWidget);

      // 3) Settings tab -> Export HAR 1.2
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Export HAR 1.2'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Export HAR 1.2'), findsOneWidget);
    });
  });
}
