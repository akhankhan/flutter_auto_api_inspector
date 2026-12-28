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

  group('JsonDiffEngine', () {
    test('detects added, removed, changed, and unchanged nested JSON fields',
        () {
      const before = <String, dynamic>{
        'page': 1,
        'deprecatedField': 'old_val',
        'user': <String, dynamic>{'name': 'Abid', 'role': 'member'},
        'items': <Map<String, dynamic>>[
          <String, dynamic>{'id': 1, 'price': 100},
        ],
      };
      const after = <String, dynamic>{
        'page': 1,
        'nextCursor': 'abc_2',
        'user': <String, dynamic>{'name': 'Abid', 'role': 'admin'},
        'items': <Map<String, dynamic>>[
          <String, dynamic>{'id': 1, 'price': 125},
          <String, dynamic>{'id': 2, 'price': 50},
        ],
      };

      final diff = JsonDiffEngine.compare(before, after);

      expect(diff.isIdentical, isFalse);
      expect(diff.addedCount, 3); // nextCursor, items[1].id, items[1].price
      expect(diff.removedCount, 1); // deprecatedField
      expect(diff.changedCount, 2); // user.role, items[0].price
      expect(diff.unchangedCount, 3); // page, user.name, items[0].id

      final pathsByKind = <JsonDiffKind, Set<String>>{};
      for (final e in diff.entries) {
        pathsByKind.putIfAbsent(e.kind, () => <String>{}).add(e.path);
      }

      expect(
        pathsByKind[JsonDiffKind.added],
        containsAll(
            <String>[r'$.nextCursor', r'$.items[1].id', r'$.items[1].price']),
      );
      expect(pathsByKind[JsonDiffKind.removed], contains(r'$.deprecatedField'));
      expect(
        pathsByKind[JsonDiffKind.changed],
        containsAll(<String>[r'$.user.role', r'$.items[0].price']),
      );

      final textReport = JsonDiffEngine.formatAsText(diff);
      expect(textReport, contains(r'+ $.nextCursor: "abc_2"'));
      expect(textReport, contains(r'- $.deprecatedField: "old_val"'));
      expect(textReport, contains(r'~ $.user.role: "member"  ->  "admin"'));
    });

    test('reports identical JSON payloads (including decoded JSON strings)',
        () {
      final diff = JsonDiffEngine.compare(
        '{"status":"ok","count":3}',
        const <String, dynamic>{'count': 3, 'status': 'ok'},
      );
      expect(diff.isIdentical, isTrue);
      expect(diff.totalChanges, 0);
      expect(diff.unchangedCount, 2);
    });
  });

  group('InspectorResponseDiffViewer Widget Tests', () {
    testWidgets(
        'auto-pairs same-endpoint calls from Request Details Diff button and highlights Added/Removed/Changed fields',
        (WidgetTester tester) async {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
        ),
      );

      ApiInspector.setCurrentScreen('OrdersScreen');
      final t0 = DateTime(2026, 12, 15, 14, 0, 0);

      final id1 = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/orders',
        method: 'GET',
        timestamp: t0,
      )!;
      ApiInspector.eventManager.recordResponse(
        eventId: id1,
        statusCode: 200,
        body: const <String, dynamic>{
          'status': 'pending',
          'oldFlag': true,
          'total': 100,
        },
        receivedAt: t0.add(const Duration(milliseconds: 300)),
      );

      final id2 = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/orders',
        method: 'GET',
        timestamp: t0.add(const Duration(seconds: 5)),
      )!;
      ApiInspector.eventManager.recordResponse(
        eventId: id2,
        statusCode: 200,
        body: const <String, dynamic>{
          'status': 'shipped',
          'trackingCode': 'TRK-77',
          'total': 100,
        },
        receivedAt: t0.add(const Duration(seconds: 5, milliseconds: 150)),
      );

      await tester.pumpWidget(
        const MaterialApp(
          builder: ApiInspector.builder,
          home: Scaffold(body: Text('Diff Host')),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('API'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Requests'));
      await tester.pumpAndSettle();

      // Open latest /api/orders call
      await tester.tap(find.text('/api/orders').first);
      await tester.pumpAndSettle();

      // Scroll action bar if needed & tap Diff button
      await tester.ensureVisible(find.text('Diff'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Diff'));
      await tester.pumpAndSettle();

      expect(find.text('Response Diff'), findsOneWidget);
      expect(find.text('+1 Added'), findsOneWidget);
      expect(find.text('-1 Removed'), findsOneWidget);
      expect(find.text('~1 Changed'), findsOneWidget);

      // Verify paths & values rendered
      expect(find.text(r'$.trackingCode'), findsOneWidget);
      expect(find.text(r'$.oldFlag'), findsOneWidget);
      expect(find.text(r'$.status'), findsOneWidget);

      // Toggle off Changes Only -> reveals unchanged `$.total`
      await tester.tap(find.text('Changes Only'));
      await tester.pumpAndSettle();
      expect(find.text(r'$.total'), findsOneWidget);
    });
  });
}
