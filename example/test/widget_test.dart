import 'package:flutter_auto_api_inspector/flutter_auto_api_inspector.dart';
import 'package:flutter_auto_api_inspector_example/main.dart';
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

  testWidgets(
      'DemoShopApp renders HomeScreen and auto-loads CategoriesScreen APIs',
      (WidgetTester tester) async {
    await tester.pumpWidget(const DemoShopApp());
    await tester.pumpAndSettle();

    expect(find.text('Flutter Auto API Inspector Demo'), findsOneWidget);
    expect(find.text('API'), findsOneWidget);

    await tester.tap(find.text('Show Category Screen (Auto-Loads API Data)'));
    await tester.pumpAndSettle();

    expect(find.text('CategoriesScreen'), findsOneWidget);
    expect(find.text('Electronics & Gadgets'), findsOneWidget);
    expect(find.text('Fashion & Apparel'), findsOneWidget);

    final grouped = ApiInspector.storage.eventsGroupedByScreen();
    expect(grouped['CategoriesScreen']?.length, 2);
    expect(
      grouped['CategoriesScreen']!.first.callerName,
      'CategoriesController.fetchCategoriesBundle',
    );
  });
}
