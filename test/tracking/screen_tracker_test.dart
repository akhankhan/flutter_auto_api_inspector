// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_auto_api_inspector/flutter_auto_api_inspector.dart';
import 'package:flutter_test/flutter_test.dart';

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

  group('Screen Tracking & NavigatorObserver', () {
    testWidgets(
        'detects route transitions and preserves screen during in-flight request',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: <NavigatorObserver>[
            ApiInspector.navigatorObserver,
          ],
          initialRoute: '/home',
          routes: <String, WidgetBuilder>{
            '/home': (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => Navigator.pushNamed(context, '/profile'),
                    child: const Text('Go Profile'),
                  ),
                ),
            '/profile': (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Back Home'),
                  ),
                ),
          },
        ),
      );

      expect(ApiInspector.currentScreen, 'HomeScreen');

      // Start an async request while on HomeScreen.
      final inFlightId = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/home/feed',
        method: 'GET',
      );

      // Navigate to ProfileScreen BEFORE the response arrives.
      await tester.tap(find.text('Go Profile'));
      await tester.pumpAndSettle();
      expect(ApiInspector.currentScreen, 'ProfileScreen');

      // Complete the earlier request — MUST still belong to HomeScreen!
      ApiInspector.eventManager.recordResponse(
        eventId: inFlightId,
        statusCode: 200,
        body: <String, dynamic>{'ok': true},
      );

      // Fire a new request on ProfileScreen.
      final profileReqId = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/profile',
        method: 'GET',
      );
      ApiInspector.eventManager.recordResponse(
        eventId: profileReqId,
        statusCode: 200,
      );

      final grouped = ApiInspector.storage.eventsGroupedByScreen();
      expect(grouped['HomeScreen']?.length, 1);
      expect(grouped['HomeScreen']!.first.url, endsWith('/home/feed'));
      expect(grouped['ProfileScreen']?.length, 1);
      expect(grouped['ProfileScreen']!.first.url, endsWith('/profile'));

      // Pop back to HomeScreen.
      await tester.tap(find.text('Back Home'));
      await tester.pumpAndSettle();
      expect(ApiInspector.currentScreen, 'HomeScreen');
    });

    test(
        'supports manual screen updates for bottom tabs and formats route names',
        () {
      expect(ApiInspectorNavigatorObserver.formatRouteName('/'), 'HomeScreen');
      expect(
        ApiInspectorNavigatorObserver.formatRouteName('/products'),
        'ProductsScreen',
      );
      expect(
        ApiInspectorNavigatorObserver.formatRouteName('/orders/42'),
        'OrdersDetailScreen',
      );
      expect(
        ApiInspectorNavigatorObserver.formatRouteName('CheckoutScreen'),
        'CheckoutScreen',
      );

      ApiInspector.setCurrentScreen('CartTab');
      expect(ApiInspector.currentScreen, 'CartTab');
    });
  });
}
