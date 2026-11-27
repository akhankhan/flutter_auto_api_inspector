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

  group('ApiInspectorOverlay & Dashboard Widget Tests', () {
    testWidgets(
        'opens dashboard from floating button, inspects screens, details, JSON, and Console',
        (WidgetTester tester) async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: true,
          captureAppConsoleLogs: false,
          showFloatingButton: true,
          enableDashboard: true,
        ),
        consoleOutputSink: (_) {},
      );

      ApiInspector.setCurrentScreen('HomeScreen');
      final id1 = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/products?sort=top',
        method: 'GET',
        headers: <String, dynamic>{'Authorization': 'Bearer hidden'},
      );
      ApiInspector.eventManager.recordResponse(
        eventId: id1,
        statusCode: 200,
        body: <String, dynamic>{
          'success': true,
          'items': <Map<String, dynamic>>[
            <String, dynamic>{'id': 1, 'title': 'Laptop'},
          ],
        },
      );

      ApiInspector.setCurrentScreen('OrdersScreen');
      final id2 = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/orders/history',
        method: 'GET',
      );
      ApiInspector.eventManager.recordResponse(
        eventId: id2,
        statusCode: 500,
        statusMessage: 'Internal Server Error',
        body: <String, dynamic>{'error': 'db_timeout'},
      );

      ApiInspector.log('Checkout initialized', tag: 'APP');

      await tester.pumpWidget(
        const MaterialApp(
          builder: ApiInspector.builder,
          home: Scaffold(body: Center(child: Text('Host App UI'))),
        ),
      );
      await tester.pumpAndSettle();

      // Floating trigger is visible alongside host app
      expect(find.text('Host App UI'), findsOneWidget);
      expect(find.text('API'), findsOneWidget);

      // Tap floating button to open Inspector Dashboard
      await tester.tap(find.text('API'));
      await tester.pumpAndSettle();

      expect(find.text('API Inspector'), findsOneWidget);
      expect(find.text('Total Requests'), findsOneWidget);

      // Switch to Screens tab and verify screen-wise grouping
      await tester.tap(find.text('Screens'));
      await tester.pumpAndSettle();
      expect(find.text('OrdersScreen'), findsWidgets);
      expect(find.text('HomeScreen'), findsWidgets);

      // Switch to Console tab and verify In-App Debug Console
      await tester.tap(find.text('Console'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Checkout initialized'), findsOneWidget);

      // Switch to Requests tab, tap first request, and open Response + Headers tabs
      await tester.tap(find.text('Requests'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('/api/products'));
      await tester.pumpAndSettle();

      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('cURL'), findsOneWidget);

      await tester.tap(find.text('Response'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Laptop'), findsOneWidget);

      // Toggle Raw view in JsonViewer
      await tester.tap(find.text('Raw'));
      await tester.pumpAndSettle();
      expect(find.text('Tree'), findsOneWidget);

      // Close Inspector
      await tester.tap(find.byTooltip('Close Inspector'));
      await tester.pumpAndSettle();
      expect(find.text('API Inspector'), findsNothing);
      expect(find.text('API'), findsOneWidget);
    });

    testWidgets(
        'disabled config renders host app directly with zero overlay UI',
        (WidgetTester tester) async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: false,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );

      await tester.pumpWidget(
        const MaterialApp(
          builder: ApiInspector.builder,
          home: Scaffold(body: Text('Clean Release App')),
        ),
      );

      expect(find.text('Clean Release App'), findsOneWidget);
      expect(find.text('API'), findsNothing);
    });

    testWidgets(
        'minimized restore pill updates live when new API requests arrive',
        (WidgetTester tester) async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );

      await tester.pumpWidget(
        const MaterialApp(
          builder: ApiInspector.builder,
          home: Scaffold(body: Text('Live App')),
        ),
      );

      // Open then minimize while 0 requests exist
      await tester.tap(find.text('API'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Minimize'));
      await tester.pumpAndSettle();

      expect(find.text('Restore Inspector (0)'), findsOneWidget);

      // Trigger a new API request while minimized
      final id = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/orders',
        method: 'GET',
      );
      ApiInspector.eventManager.recordResponse(eventId: id, statusCode: 200);
      await tester.pumpAndSettle();

      expect(find.text('Restore Inspector (1)'), findsOneWidget);
    });

    testWidgets(
        'displays Prefetched from origin badge in request list and details',
        (WidgetTester tester) async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
          screenRules: <String, String>{'/api/profile': 'ProfileScreen'},
        ),
      );

      ApiInspector.setCurrentScreen('HomeScreen');
      final id = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/profile',
        method: 'GET',
      );
      ApiInspector.eventManager.recordResponse(eventId: id, statusCode: 200);

      await tester.pumpWidget(
        const MaterialApp(
          builder: ApiInspector.builder,
          home: Scaffold(body: Text('Host App')),
        ),
      );

      await tester.tap(find.text('API'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Requests'));
      await tester.pumpAndSettle();

      expect(find.text('ProfileScreen'), findsOneWidget);
      expect(find.text('Prefetched from HomeScreen'), findsOneWidget);

      await tester.tap(find.text('/api/profile'));
      await tester.pumpAndSettle();
      expect(find.text('Triggered From'), findsOneWidget);
      expect(find.text('URL screen rule'), findsOneWidget);
    });
  });
}
