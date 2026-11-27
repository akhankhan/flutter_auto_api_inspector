import 'dart:convert';

import 'package:flutter_auto_api_inspector/flutter_auto_api_inspector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    ApiInspector.dispose();
  });

  tearDown(() {
    ApiInspector.dispose();
  });

  group('ApiInspector core lifecycle', () {
    test('captures request and updates same ApiEvent on response', () {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );

      final id = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/products?page=1',
        method: 'GET',
        clientType: 'dio',
      );
      expect(id, isNotNull);
      expect(ApiInspector.events.length, 1);
      expect(ApiInspector.events.first.status, ApiEventStatus.pending);

      ApiInspector.eventManager.recordResponse(
        eventId: id,
        statusCode: 200,
        statusMessage: 'OK',
        body: <String, dynamic>{'success': true, 'count': 10},
      );

      expect(ApiInspector.events.length, 1);
      final event = ApiInspector.events.first;
      expect(event.id, id);
      expect(event.status, ApiEventStatus.success);
      expect(event.statusCode, 200);
      expect(
          event.responseBody, <String, dynamic>{'success': true, 'count': 10});
      expect(event.duration, isNotNull);
    });

    test('enforces bounded FIFO history limit and clears cleanly', () {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
          maxRequests: 3,
        ),
      );

      for (var i = 1; i <= 5; i++) {
        final id = ApiInspector.eventManager.recordRequestStart(
          url: 'https://api.example.com/item/$i',
          method: 'GET',
        );
        ApiInspector.eventManager.recordResponse(eventId: id, statusCode: 200);
      }

      expect(ApiInspector.events.length, 3);
      expect(ApiInspector.events.first.url, endsWith('/item/5'));
      expect(ApiInspector.events.last.url, endsWith('/item/3'));

      ApiInspector.clearHistory();
      expect(ApiInspector.events, isEmpty);
    });

    test('disabled debugger and paused state ignore new captures', () {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: false,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );

      final disabledId = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/disabled',
        method: 'GET',
      );
      expect(disabledId, isNull);
      expect(ApiInspector.events, isEmpty);

      ApiInspector.updateConfig(
        const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );
      ApiInspector.pause();
      final pausedId = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/paused',
        method: 'GET',
      );
      expect(pausedId, isNull);

      ApiInspector.resume();
      final resumedId = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/resumed',
        method: 'GET',
      );
      expect(resumedId, isNotNull);
      expect(ApiInspector.events.length, 1);
    });

    test('dispose clears all in-memory data with no unexpected persistence',
        () {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );
      ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/temp',
        method: 'GET',
      );
      expect(ApiInspector.events.length, 1);

      ApiInspector.dispose();
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );
      expect(ApiInspector.events, isEmpty);
      expect(ApiInspector.consoleLogs, isEmpty);
    });

    test('exports history as valid masked JSON with metrics summary', () {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );
      final id = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/login',
        method: 'POST',
        headers: <String, dynamic>{'Authorization': 'Bearer secret_123'},
        body: <String, dynamic>{'password': 'hidden_password'},
      );
      ApiInspector.eventManager.recordResponse(
        eventId: id,
        statusCode: 200,
        body: <String, dynamic>{'access_token': 'jwt_secret'},
      );

      final exported = ApiInspector.exportHistoryAsJson();
      expect(exported, isNot(contains('secret_123')));
      expect(exported, isNot(contains('hidden_password')));
      expect(exported, isNot(contains('jwt_secret')));
      expect(exported, contains('***MASKED***'));

      final decoded = jsonDecode(exported) as Map<String, dynamic>;
      expect((decoded['summary'] as Map<String, dynamic>)['totalRequests'], 1);
      expect((decoded['events'] as List<dynamic>).length, 1);
    });
  });
}
