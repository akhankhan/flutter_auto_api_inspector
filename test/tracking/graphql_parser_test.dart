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

  group('GraphQlParser & Smart Operation Detection', () {
    test('parses named query, mutation, subscription, and anonymous root field',
        () {
      final q = GraphQlParser.parseRequest(
        method: 'POST',
        url: 'https://api.example.com/graphql',
        body: <String, dynamic>{
          'operationName': 'GetOrders',
          'query':
              'query GetOrders(\$limit: Int) { orders(limit: \$limit) { id } }',
          'variables': <String, dynamic>{'limit': 20},
        },
      );
      expect(q, isNotNull);
      expect(q!.operationType, GraphQlOperationType.query);
      expect(q.operationName, 'GetOrders');
      expect(q.displayTitle, 'query GetOrders');
      expect(q.variables, <String, dynamic>{'limit': 20});

      final m = GraphQlParser.parseRequest(
        method: 'POST',
        url: 'https://api.example.com/graphql',
        body: <String, dynamic>{
          'query':
              '# update user\nmutation UpdateProfile { updateProfile { ok } }',
        },
      );
      expect(m, isNotNull);
      expect(m!.operationType, GraphQlOperationType.mutation);
      expect(m.operationName, 'UpdateProfile');
      expect(m.displayTitle, 'mutation UpdateProfile');

      final sub = GraphQlParser.parseRequest(
        method: 'POST',
        url: 'https://api.example.com/graphql',
        body: <String, dynamic>{
          'query': 'subscription OnOrderUpdated { orderUpdated { id } }',
        },
      );
      expect(sub, isNotNull);
      expect(sub!.operationType, GraphQlOperationType.subscription);
      expect(sub.displayTitle, 'subscription OnOrderUpdated');

      // Anonymous shorthand query infers root field name
      final anon = GraphQlParser.parseRequest(
        method: 'POST',
        url: 'https://api.example.com/graphql',
        body: <String, dynamic>{
          'query': '{ viewer { id email } }',
        },
      );
      expect(anon, isNotNull);
      expect(anon!.operationType, GraphQlOperationType.query);
      expect(anon.operationName, 'viewer');
      expect(anon.displayTitle, 'query viewer');
    });

    test(
        'parses batched GraphQL arrays, GET queries, and avoids REST false positives',
        () {
      final batched = GraphQlParser.parseRequest(
        method: 'POST',
        url: 'https://api.example.com/graphql',
        body: <Map<String, dynamic>>[
          <String, dynamic>{
            'operationName': 'GetOrders',
            'query': 'query GetOrders { orders { id } }',
          },
          <String, dynamic>{
            'operationName': 'GetProfile',
            'query': 'query GetProfile { me { id } }',
          },
        ],
      );
      expect(batched, isNotNull);
      expect(batched!.isBatched, isTrue);
      expect(batched.batchOperationNames, <String>['GetOrders', 'GetProfile']);
      expect(batched.displayTitle, 'batch (2): GetOrders, GetProfile');

      final getGql = GraphQlParser.parseRequest(
        method: 'GET',
        url: 'https://api.example.com/graphql?operationName=GetFeed',
        queryParameters: const <String, dynamic>{
          'operationName': 'GetFeed',
          'query': 'query GetFeed { feed { id } }',
        },
      );
      expect(getGql, isNotNull);
      expect(getGql!.displayTitle, 'query GetFeed');

      // Standard REST search call with {"query": "shoes"} must NOT match GraphQL!
      final restSearch = GraphQlParser.parseRequest(
        method: 'POST',
        url: 'https://api.example.com/api/products/search',
        body: const <String, dynamic>{'query': 'running shoes', 'page': 1},
      );
      expect(restSearch, isNull);
    });

    test('captures GraphQL errors on HTTP 200, filters, and console formatting',
        () {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );

      final gqlId = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/graphql',
        method: 'POST',
        body: const <String, dynamic>{
          'operationName': 'UpdateProfile',
          'query': 'mutation UpdateProfile { updateProfile { id } }',
        },
      )!;
      ApiInspector.eventManager.recordResponse(
        eventId: gqlId,
        statusCode: 200,
        body: const <String, dynamic>{
          'data': null,
          'errors': <Map<String, dynamic>>[
            <String, dynamic>{'message': 'Unauthorized mutation'},
          ],
        },
      );

      final restId = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/health',
        method: 'GET',
      )!;
      ApiInspector.eventManager
          .recordResponse(eventId: restId, statusCode: 200);

      final gqlEvent = ApiInspector.storage.getEventById(gqlId)!;
      final restEvent = ApiInspector.storage.getEventById(restId)!;

      expect(gqlEvent.isGraphQl, isTrue);
      expect(gqlEvent.displayTitle, 'mutation UpdateProfile');
      expect(gqlEvent.graphQl!.hasErrors, isTrue);
      expect(
          gqlEvent.graphQl!.graphQlErrors, <String>['Unauthorized mutation']);
      expect(restEvent.isGraphQl, isFalse);

      // Filter by onlyGraphQl and by operation name search
      const onlyGqlFilter = InspectorFilter(onlyGraphQl: true);
      expect(onlyGqlFilter.matches(gqlEvent), isTrue);
      expect(onlyGqlFilter.matches(restEvent), isFalse);

      const searchFilter = InspectorFilter(searchQuery: 'UpdateProfile');
      expect(searchFilter.matches(gqlEvent), isTrue);
      expect(searchFilter.matches(restEvent), isFalse);

      // Console log contains [GRAPHQL] & [GRAPHQL ERRORS]
      final log = LogFormatter.formatCompletion(gqlEvent, ApiInspector.config);
      expect(log, contains('[GRAPHQL] mutation UpdateProfile'));
      expect(log, contains('[GRAPHQL ERRORS] Unauthorized mutation'));
    });

    testWidgets(
        'renders query GetOrders & mutation UpdateProfile in list, GraphQL filter, and details card',
        (WidgetTester tester) async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );

      ApiInspector.setCurrentScreen('OrdersScreen');
      final qId = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/graphql',
        method: 'POST',
        body: const <String, dynamic>{
          'operationName': 'GetOrders',
          'query': 'query GetOrders { orders { id status } }',
        },
      )!;
      ApiInspector.eventManager.recordResponse(
        eventId: qId,
        statusCode: 200,
        body: const <String, dynamic>{
          'data': <String, dynamic>{'orders': <dynamic>[]},
        },
      );

      final mId = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/graphql',
        method: 'POST',
        body: const <String, dynamic>{
          'operationName': 'UpdateProfile',
          'query': 'mutation UpdateProfile { updateProfile { ok } }',
        },
      )!;
      ApiInspector.eventManager.recordResponse(
        eventId: mId,
        statusCode: 200,
        body: const <String, dynamic>{
          'data': <String, dynamic>{
            'updateProfile': <String, dynamic>{'ok': true}
          },
        },
      );

      await tester.pumpWidget(
        const MaterialApp(
          builder: ApiInspector.builder,
          home: Scaffold(body: Text('GraphQL App')),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('API'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Requests'));
      await tester.pumpAndSettle();

      expect(find.text('query GetOrders'), findsOneWidget);
      expect(find.text('mutation UpdateProfile'), findsOneWidget);
      expect(find.text('GQL'), findsNWidgets(2));
      expect(find.text('GraphQL'), findsOneWidget);

      await tester.tap(find.text('query GetOrders'));
      await tester.pumpAndSettle();

      expect(find.text('GRAPHQL OPERATION'), findsOneWidget);
      expect(find.text('Copy Query'), findsOneWidget);
    });
  });
}
