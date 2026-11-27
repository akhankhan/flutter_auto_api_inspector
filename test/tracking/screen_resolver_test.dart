import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_auto_api_inspector/flutter_auto_api_inspector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _StubDioAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode(<String, dynamic>{'ok': true, 'path': options.path}),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _StubHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bytes = utf8.encode('{"ok":true}');
    return http.StreamedResponse(
      Stream<List<int>>.value(bytes),
      200,
      contentLength: bytes.length,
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

  group('3-Level Screen Resolution & Prefetch Tracking', () {
    test(
      'Priority 1 (Dio extra) > Priority 2 (screenRules) > Priority 3 (activeRoute)',
      () async {
        ApiInspector.initialize(
          config: const ApiInspectorConfig(
            enabled: true,
            showConsoleLogs: false,
            captureAppConsoleLogs: false,
            screenRules: <String, String>{
              '/api/profile': 'ProfileScreen',
              '/api/orders': 'OrdersScreen',
              '/api/orders/*/items': 'OrderDetailScreen',
              'regex:^/api/v\\d+/cart': 'CartScreen',
            },
          ),
        );

        ApiInspector.setCurrentScreen('HomeScreen');

        final dio = ApiInspector.createDio(
          BaseOptions(baseUrl: 'https://api.example.com'),
        )..httpClientAdapter = _StubDioAdapter();

        // Priority 3: No override, no matching rule -> Active screen (HomeScreen)
        await dio.get<dynamic>('/api/home/banners');

        // Priority 2: Matches URL rule '/api/profile' -> ProfileScreen (prefetched from HomeScreen)
        await dio.get<dynamic>('/api/profile');

        // Priority 2 (most specific wildcard wins over '/api/orders'):
        await dio.get<dynamic>('/api/orders/99/items');

        // Priority 2 (regex rule):
        await dio.get<dynamic>('/api/v2/cart');

        // Priority 1: Explicit Dio extra override beats URL rule '/api/profile'
        await dio.get<dynamic>(
          '/api/profile',
          options: ApiInspector.screenOptions('SettingsScreen'),
        );

        final events = ApiInspector.events.reversed.toList();
        expect(events.length, 5);

        // 0: Active route
        expect(events[0].screenName, 'HomeScreen');
        expect(events[0].triggeredFromScreen, 'HomeScreen');
        expect(events[0].isPrefetched, isFalse);
        expect(events[0].screenSource, ScreenResolutionSource.activeRoute);

        // 1: URL rule match
        expect(events[1].screenName, 'ProfileScreen');
        expect(events[1].triggeredFromScreen, 'HomeScreen');
        expect(events[1].isPrefetched, isTrue);
        expect(events[1].screenSource, ScreenResolutionSource.urlRule);

        // 2: Wildcard specificity match
        expect(events[2].screenName, 'OrderDetailScreen');
        expect(events[2].triggeredFromScreen, 'HomeScreen');
        expect(events[2].isPrefetched, isTrue);

        // 3: Regex rule match
        expect(events[3].screenName, 'CartScreen');
        expect(events[3].isPrefetched, isTrue);

        // 4: Explicit override wins over URL rule
        expect(events[4].screenName, 'SettingsScreen');
        expect(events[4].triggeredFromScreen, 'HomeScreen');
        expect(events[4].isPrefetched, isTrue);
        expect(events[4].screenSource, ScreenResolutionSource.requestOverride);
      },
    );

    test(
      'ApiInspector.withScreen overrides owning screen for package:http and async calls',
      () async {
        ApiInspector.initialize(
          config: const ApiInspectorConfig(
            enabled: true,
            showConsoleLogs: false,
            captureAppConsoleLogs: false,
          ),
        );

        ApiInspector.setCurrentScreen('HomeScreen');
        final client = ApiInspector.attachHttp(_StubHttpClient());

        await ApiInspector.withScreen(
          'ProfileScreen',
          () async {
            await Future<void>.delayed(const Duration(milliseconds: 5));
            await client.get(Uri.parse('https://api.example.com/api/me'));
          },
        );

        // Outside withScreen -> reverts back to active route (HomeScreen)
        await client.get(Uri.parse('https://api.example.com/api/home'));

        expect(ApiInspector.events.length, 2);
        final homeEvent = ApiInspector.events[0];
        final prefetchedEvent = ApiInspector.events[1];

        expect(prefetchedEvent.screenName, 'ProfileScreen');
        expect(prefetchedEvent.triggeredFromScreen, 'HomeScreen');
        expect(prefetchedEvent.isPrefetched, isTrue);
        expect(
          prefetchedEvent.screenSource,
          ScreenResolutionSource.requestOverride,
        );

        expect(homeEvent.screenName, 'HomeScreen');
        expect(homeEvent.isPrefetched, isFalse);
      },
    );

    test('LogFormatter includes Prefetched origin badge in console output', () {
      const config = ApiInspectorConfig(
        enabled: true,
        useColoredConsoleLogs: false,
        screenRules: <String, String>{'/api/profile': 'ProfileScreen'},
      );
      ApiInspector.initialize(config: config);
      ApiInspector.setCurrentScreen('HomeScreen');

      final id = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/profile',
        method: 'GET',
      );
      final event = ApiInspector.storage.getEventById(id!)!;
      final formatted = LogFormatter.formatRequest(event, config);

      expect(
        formatted,
        contains('Screen: ProfileScreen [Prefetched from HomeScreen]'),
      );
    });
  });
}
