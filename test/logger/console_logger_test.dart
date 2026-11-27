import 'package:flutter_auto_api_inspector/flutter_auto_api_inspector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    ApiInspector.dispose();
  });

  tearDown(() {
    ApiInspector.dispose();
  });

  group('ConsoleLogger & In-App Debug Console', () {
    test(
        'prints structured API logs to console sink and mirrors into In-App Console',
        () {
      final printedLines = <String>[];
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: true,
          captureAppConsoleLogs: true,
          useColoredConsoleLogs: false,
        ),
        consoleOutputSink: printedLines.add,
      );

      ApiInspector.setCurrentScreen('ProductsScreen');
      final id = ApiInspector.eventManager.recordRequestStart(
        url: 'https://api.example.com/products',
        method: 'GET',
      );
      ApiInspector.eventManager.recordResponse(
        eventId: id,
        statusCode: 200,
        statusMessage: 'OK',
        body: <String, dynamic>{'success': true, 'count': 10},
      );

      expect(printedLines.length, 2);
      expect(printedLines.first,
          contains('[API INSPECTOR] Screen: ProductsScreen'));
      expect(printedLines.first,
          contains('[REQUEST] GET https://api.example.com/products'));
      expect(printedLines.last, contains('[RESPONSE] Status: 200 OK'));
      expect(printedLines.last, contains('[PERFORMANCE] Duration:'));

      // Also stored in In-App Debug Console
      expect(
        ApiInspector.consoleLogs.any((l) => l.relatedEventId == id),
        isTrue,
      );
    });

    test(
        'captures print() via runWithConsoleCapture and custom ApiInspector.log',
        () {
      final printedLines = <String>[];
      ApiInspector.initialize(
        config: const ApiInspectorConfig(
          enabled: true,
          showConsoleLogs: true,
          captureAppConsoleLogs: true,
        ),
        consoleOutputSink: printedLines.add,
      );

      ApiInspector.runWithConsoleCapture(() {
        print('Hello from app print');
      });
      ApiInspector.log(
        'Custom payment warning',
        level: ConsoleLogLevel.warning,
        tag: 'PAYMENTS',
      );

      expect(
        ApiInspector.consoleLogs.any(
          (e) => e.tag == 'PRINT' && e.message.contains('Hello from app print'),
        ),
        isTrue,
      );
      expect(
        ApiInspector.consoleLogs.any(
          (e) =>
              e.tag == 'PAYMENTS' &&
              e.level == ConsoleLogLevel.warning &&
              e.message.contains('Custom payment warning'),
        ),
        isTrue,
      );
    });
  });
}
