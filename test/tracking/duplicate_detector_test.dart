import 'package:flutter_auto_api_inspector/flutter_auto_api_inspector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    ApiInspector.dispose();
  });

  tearDown(() {
    ApiInspector.dispose();
  });

  group('DuplicateDetector & Duplicate API Call Detection', () {
    test('detects 2x and 3x duplicates within window and tracks burst root',
        () {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
          enableDuplicateDetection: true,
          duplicateWindow: Duration(seconds: 3),
        ),
      );

      ApiInspector.setCurrentScreen('ScheduleScreen');
      final t0 = DateTime(2026, 12, 8, 12, 0, 0, 0);

      final id1 = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/v2/events?page=1&limit=20',
        method: 'GET',
        timestamp: t0,
      )!;
      ApiInspector.eventManager.recordResponse(eventId: id1, statusCode: 200);

      // Reordered query params within 150ms should still match as 2x Duplicate.
      final id2 = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/v2/events?limit=20&page=1',
        method: 'GET',
        timestamp: t0.add(const Duration(milliseconds: 150)),
      )!;
      ApiInspector.eventManager.recordResponse(eventId: id2, statusCode: 200);

      // Third identical call 400ms after #2 should flag as 3x Duplicate pointing to id1.
      final id3 = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/v2/events?page=1&limit=20',
        method: 'GET',
        timestamp: t0.add(const Duration(milliseconds: 550)),
      )!;
      ApiInspector.eventManager.recordResponse(eventId: id3, statusCode: 200);

      final e1 = ApiInspector.storage.getEventById(id1)!;
      final e2 = ApiInspector.storage.getEventById(id2)!;
      final e3 = ApiInspector.storage.getEventById(id3)!;

      expect(e1.isDuplicate, isFalse);
      expect(e1.duplicateCount, 1);

      expect(e2.isDuplicate, isTrue);
      expect(e2.duplicateInfo!.occurrenceCount, 2);
      expect(e2.duplicateInfo!.badgeLabel, '2x Duplicate');
      expect(e2.duplicateInfo!.firstEventId, id1);
      expect(e2.duplicateInfo!.previousEventId, id1);
      expect(
        e2.duplicateInfo!.deltaFromPrevious,
        const Duration(milliseconds: 150),
      );

      expect(e3.isDuplicate, isTrue);
      expect(e3.duplicateInfo!.occurrenceCount, 3);
      expect(e3.duplicateInfo!.badgeLabel, '3x Duplicate');
      expect(e3.duplicateInfo!.firstEventId, id1);
      expect(e3.duplicateInfo!.previousEventId, id2);
      expect(
        e3.duplicateInfo!.deltaFromPrevious,
        const Duration(milliseconds: 400),
      );

      // Live O(1) counter, metrics, and filter checks
      expect(ApiInspector.storage.duplicateCount, 2);
      final metrics = ApiInspector.metrics;
      expect(metrics.duplicates, 2);
      expect(metrics.screenMetrics.single.duplicates, 2);

      const dupFilter = InspectorFilter(onlyDuplicates: true);
      expect(dupFilter.hasActiveFilters, isTrue);
      expect(dupFilter.matches(e1), isFalse);
      expect(dupFilter.matches(e2), isTrue);
      expect(dupFilter.matches(e3), isTrue);

      // Serialization includes duplicate metadata
      final json = e2.toJson();
      expect(json['duplicate'], isA<Map<String, dynamic>>());
      expect((json['duplicate'] as Map<String, dynamic>)['occurrenceCount'], 2);

      // Console log includes [DUPLICATE] warning
      final log = LogFormatter.formatRequest(e2, ApiInspector.config);
      expect(log, contains('[DUPLICATE] 2x Duplicate'));
    });

    test('distinguishes different bodies/params and respects window expiry',
        () {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
          enableDuplicateDetection: true,
          duplicateWindow: Duration(seconds: 2),
        ),
      );

      final t0 = DateTime(2026, 12, 8, 12, 0, 0);

      // POST with canonical JSON body
      final id1 = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/orders',
        method: 'POST',
        body: <String, dynamic>{'qty': 2, 'sku': 'ABC'},
        timestamp: t0,
      )!;

      // Same JSON body with different key order -> duplicate!
      final id2 = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/orders',
        method: 'POST',
        body: '{"sku":"ABC","qty":2}',
        timestamp: t0.add(const Duration(milliseconds: 250)),
      )!;

      // Different payload -> NOT duplicate
      final id3 = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/orders',
        method: 'POST',
        body: <String, dynamic>{'qty': 5, 'sku': 'ABC'},
        timestamp: t0.add(const Duration(milliseconds: 300)),
      )!;

      // Identical payload AFTER the 2s window expires -> NOT duplicate
      final id4 = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/orders',
        method: 'POST',
        body: <String, dynamic>{'qty': 2, 'sku': 'ABC'},
        timestamp: t0.add(const Duration(seconds: 4)),
      )!;

      expect(ApiInspector.storage.getEventById(id1)!.isDuplicate, isFalse);
      expect(ApiInspector.storage.getEventById(id2)!.isDuplicate, isTrue);
      expect(ApiInspector.storage.getEventById(id3)!.isDuplicate, isFalse);
      expect(ApiInspector.storage.getEventById(id4)!.isDuplicate, isFalse);
    });

    test('skips duplicate flagging when disabled or when call is a Replay', () {
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: false,
          captureAppConsoleLogs: false,
          enableDuplicateDetection: true,
          duplicateWindow: Duration(seconds: 5),
        ),
      );

      final t0 = DateTime(2026, 12, 8, 12, 0, 0);
      final id1 = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/profile',
        method: 'GET',
        timestamp: t0,
      )!;

      // Manual replay right after id1 must NOT be flagged as an accidental duplicate bug.
      final replayId = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/profile',
        method: 'GET',
        replayedFromEventId: id1,
        timestamp: t0.add(const Duration(milliseconds: 50)),
      )!;

      final replayEvent = ApiInspector.storage.getEventById(replayId)!;
      expect(replayEvent.isReplayed, isTrue);
      expect(replayEvent.isDuplicate, isFalse);

      // Disabling detection suppresses duplicate tagging completely.
      ApiInspector.updateConfig(
        ApiInspector.config.copyWith(enableDuplicateDetection: false),
      );
      final id3 = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/api/profile',
        method: 'GET',
        timestamp: t0.add(const Duration(milliseconds: 100)),
      )!;
      expect(ApiInspector.storage.getEventById(id3)!.isDuplicate, isFalse);
    });
  });
}
