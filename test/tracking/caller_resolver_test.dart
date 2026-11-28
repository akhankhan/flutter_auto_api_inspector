import 'dart:typed_data';

import 'package:dio/dio.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_auto_api_inspector/flutter_auto_api_inspector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _MockDioAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      '{"ok":true}',
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class TestApiProvider {
  TestApiProvider(this.dio, this.httpClient);
  final Dio dio;
  final http.Client httpClient;

  Future<void> getViaDio(String path, {Options? options}) =>
      dio.get<dynamic>(path, options: options);

  Future<void> getViaHttp(String url) => httpClient.get(Uri.parse(url));
}

class PunchListController {
  PunchListController(this.api);
  final TestApiProvider api;

  Future<void> fetchOpenPunchlists() => api.getViaDio('/api/punchlists');
  Future<void> syncViaHttp() =>
      api.getViaHttp('https://api.example.com/api/sync');
}

class _PunchListScreenState {
  _PunchListScreenState(this.controller);
  final PunchListController controller;

  Future<void> initState() => controller.fetchOpenPunchlists();
}

void main() {
  tearDown(ApiInspector.dispose);

  group('CallerResolver — Stack Parsing & Role Classification', () {
    const config = ApiInspectorConfig(enabled: true);

    test(
      'resolves Controller, UI Widget, and ApiProvider wrapper from Dart VM stack',
      () {
        final fakeVmTrace = StackTrace.fromString('''
#0      ApiInspectorDioInterceptor.onRequest (package:flutter_auto_api_inspector/src/interceptors/dio_interceptor.dart:70:28)
#1      DioMixin.fetch (package:dio/src/dio_mixin.dart:510:14)
#2      ApiProvider.getRequest (package:focussubs/managers/api_provider.dart:54:18)
#3      PunchListController.getOpenPunchlists (package:focussubs/controllers/punchlist_controller.dart:142:24)
#4      _DashboardScreenState.initState.<anonymous closure> (package:focussubs/view/dashboard_screen.dart:67:15)
#5      StatefulElement._firstBuild (package:flutter/src/widgets/framework.dart:5612:55)
''');

        final caller = CallerResolver.resolve(
          config: config,
          primaryStack: fakeVmTrace,
        );

        expect(caller, isNotNull);
        expect(caller!.displayLabel, 'PunchListController.getOpenPunchlists');
        expect(caller.shortLocation, 'punchlist_controller.dart:142');
        expect(
          caller.ideLocation,
          'package:focussubs/controllers/punchlist_controller.dart:142:24',
        );
        expect(caller.uiDisplayLabel, 'DashboardScreen.initState');
        expect(caller.serviceDisplayLabel, 'ApiProvider.getRequest');
        expect(caller.callChain.length, 3);
        expect(caller.callChain.first.role, CallerRole.uiWidget);
        expect(caller.callChain[1].role, CallerRole.controller);
        expect(caller.callChain.last.role, CallerRole.service);
      },
    );

    test('parses Flutter Web DDC and Chrome V8 stack frames accurately', () {
      final fakeDdcTrace = StackTrace.fromString('''
packages/dio/src/dio_mixin.dart 510:14                                        fetch
packages/shop_app/services/http_service.dart 33:11                            getJson
packages/shop_app/bloc/orders_cubit.dart 89:16                                OrdersCubit.prototype.loadOrders
packages/shop_app/screens/orders_page.dart 42:9                               _OrdersPageState.prototype.initState
''');

      final ddcCaller = CallerResolver.resolve(
        config: config,
        primaryStack: fakeDdcTrace,
      );
      expect(ddcCaller, isNotNull);
      expect(ddcCaller!.displayLabel, 'OrdersCubit.loadOrders');
      expect(
        ddcCaller.ideLocation,
        'package:shop_app/bloc/orders_cubit.dart:89:16',
      );
      expect(ddcCaller.uiDisplayLabel, 'OrdersPage.initState');
      expect(ddcCaller.serviceDisplayLabel, 'HttpService.getJson');

      final fakeV8Trace = StackTrace.fromString('''
Error
    at Object.ProfileViewModel.loadProfile\$0 (http://localhost:52242/packages/shop_app/viewmodels/profile_viewmodel.dart.lib.js:74:19)
    at Object._ProfileViewState.build (http://localhost:52242/packages/shop_app/ui/profile_view.dart.lib.js:29:11)
''');

      final v8Caller = CallerResolver.resolve(
        config: config,
        primaryStack: fakeV8Trace,
      );
      expect(v8Caller, isNotNull);
      expect(v8Caller!.displayLabel, 'ProfileViewModel.loadProfile');
      expect(
        v8Caller.ideLocation,
        'package:shop_app/viewmodels/profile_viewmodel.dart:74:19',
      );
      expect(v8Caller.uiDisplayLabel, 'ProfileView.build');
    });

    test('honors ignoredCallerClasses to skip custom HTTP wrappers', () {
      const customConfig = ApiInspectorConfig(
        enabled: true,
        ignoredCallerClasses: <String>['CustomGateway'],
      );
      final trace = StackTrace.fromString('''
#0      CustomGateway.send (package:app/core/custom_gateway.dart:19:7)
#1      CartHelper.refreshTotals (package:app/features/cart/cart_helper.dart:51:12)
''');

      final caller = CallerResolver.resolve(
        config: customConfig,
        primaryStack: trace,
      );
      expect(caller, isNotNull);
      expect(caller!.displayLabel, 'CartHelper.refreshTotals');
      expect(caller.serviceDisplayLabel, 'CustomGateway.send');
    });

    test(
        'infers class name from DDC filename and preserves stack across awaits',
        () async {
      final ddcBareMethodTrace = StackTrace.fromString('''
packages/focussubs/managers/api_provider.dart.lib.js 154:21   [_sendWebRequest]
packages/focussubs/controller/GC_controller.dart 84:15        [getDashboardData]
packages/focussubs/view/GC/dashboard/dashboardGC.dart 62:9    initState
''');
      final caller = CallerResolver.resolve(
        config: config,
        primaryStack: ddcBareMethodTrace,
      );
      expect(caller, isNotNull);
      expect(caller!.displayLabel, 'GCController.getDashboardData');
      expect(caller.uiDisplayLabel, 'DashboardGC.initState');
      expect(caller.serviceDisplayLabel, 'ApiProvider._sendWebRequest');

      // Flutter 3.50+ `--dartdevc-canary` format (`package:app/... line:col method` + `<fn>`):
      final canaryWebPrimary = StackTrace.fromString('''
dart-sdk/lib/_internal/js_dev_runtime/patch/core_patch.dart 749:28  get current
package:focussubs/managers/api_provider.dart 67:36                  <fn>
package:focussubs/managers/api_provider.dart 45:25                  [_sendWebRequest]
package:focussubs/managers/api_provider.dart 173:31                 <fn>
''');
      final canaryPreserved = StackTrace.fromString('''
package:focussubs/managers/api_provider.dart 143:20                 get
package:focussubs/controller/authController.dart 412:18             [getSupplies]
package:focussubs/view/auth/login.dart 95:14                        <fn>
''');
      final canaryCaller = CallerResolver.resolve(
        config: config,
        primaryStack: canaryWebPrimary,
        fallbackStack: canaryPreserved,
      );
      expect(canaryCaller, isNotNull);
      expect(canaryCaller!.displayLabel, 'AuthController.getSupplies');
      expect(canaryCaller.uiDisplayLabel, 'Login');
      expect(canaryCaller.serviceDisplayLabel, 'ApiProvider._sendWebRequest');
      expect(
        canaryCaller.ideLocation,
        'package:focussubs/controller/authController.dart:412:18',
      );

      // Filters out 3rd-party plugins (`package_info_plus`) so host UI/Controller wins:
      final pluginPollutedTrace = StackTrace.fromString('''
package:package_info_plus/package_info_plus.dart 97:12              fromPlatform
package:focussubs/view/auth/splash.dart 48:11                       [gettingAVersion]
''');
      final cleanCaller = CallerResolver.resolve(
        config: const ApiInspectorConfig(
          enabled: true,
          hostPackageName: 'focussubs',
        ),
        primaryStack: pluginPollutedTrace,
      );
      expect(cleanCaller, isNotNull);
      expect(cleanCaller!.displayLabel, 'Splash.gettingAVersion');
      expect(cleanCaller.shortLocation, 'splash.dart:48');
    });
  });

  group('End-to-End Caller Capture (Dio, http, Filter, Logs & Widget UI)', () {
    test(
      'captures live Controller + UI caller across Dio and package:http and logs IDE link',
      () async {
        final logs = <String>[];
        ApiInspector.initialize(
          config: const ApiInspectorConfig(
            enabled: true,
            useColoredConsoleLogs: false,
          ),
          consoleOutputSink: logs.add,
        );
        ApiInspector.setCurrentScreen('PunchListScreen');

        final dio = ApiInspector.createDio(
          BaseOptions(baseUrl: 'https://api.example.com'),
        );
        dio.httpClientAdapter = _MockDioAdapter();

        final mockHttp = MockClient(
          (_) async => http.Response('{"synced":true}', 200),
        );
        final httpClient = ApiInspector.attachHttp(mockHttp);

        final apiProvider = TestApiProvider(dio, httpClient);
        final controller = PunchListController(apiProvider);
        final screenState = _PunchListScreenState(controller);

        await screenState.initState();
        await controller.syncViaHttp();

        // Also test explicit withCaller override
        await ApiInspector.withCaller(
          'CheckoutBloc.submitOrder',
          () => apiProvider.getViaDio('/api/checkout'),
        );

        final events = ApiInspector.events;
        expect(events.length, 3);

        final checkoutEvent = events[0];
        expect(checkoutEvent.callerName, 'CheckoutBloc.submitOrder');
        expect(checkoutEvent.caller!.isManualOverride, isTrue);

        final httpEvent = events[1];
        expect(httpEvent.callerName, 'PunchListController.syncViaHttp');
        expect(
          httpEvent.caller!.ideLocation,
          contains('caller_resolver_test.dart:'),
        );

        final dioEvent = events[2];
        expect(dioEvent.callerName, 'PunchListController.fetchOpenPunchlists');
        expect(dioEvent.uiCallerName, 'PunchListScreen.initState');
        expect(
          logs.any(
            (l) =>
                l.contains(
                    '[CALLER] PunchListController.fetchOpenPunchlists') &&
                l.contains('caller_resolver_test.dart:'),
          ),
          isTrue,
        );

        // Verify InspectorFilter matches controller name and file name
        const ctrlFilter = InspectorFilter(searchQuery: 'PunchListController');
        expect(ctrlFilter.matches(dioEvent), isTrue);
        expect(ctrlFilter.matches(checkoutEvent), isFalse);

        const fileFilter =
            InspectorFilter(searchQuery: 'caller_resolver_test.dart');
        expect(fileFilter.matches(dioEvent), isTrue);
      },
    );

    testWidgets(
      'renders Controller badge and CALLER & UI ORIGIN details card in Dashboard',
      (tester) async {
        ApiInspector.initialize(
          config: const ApiInspectorConfig(
            enabled: true,
            showConsoleLogs: false,
          ),
        );
        ApiInspector.setCurrentScreen('PunchListScreen');

        final dio = ApiInspector.createDio(
          BaseOptions(baseUrl: 'https://api.example.com'),
        );
        dio.httpClientAdapter = _MockDioAdapter();
        final controller = PunchListController(
          TestApiProvider(
            dio,
            MockClient((_) async => http.Response('{}', 200)),
          ),
        );
        await tester.runAsync(
          () => _PunchListScreenState(controller).initState(),
        );

        await tester.pumpWidget(
          const MaterialApp(
            builder: ApiInspector.builder,
            home: Scaffold(body: Text('Host')),
          ),
        );

        ApiInspector.openDashboard(tab: InspectorTab.allRequests);
        await tester.pumpAndSettle();

        // Request list tile shows Controller badge
        expect(
          find.textContaining('PunchListController.fetchOpenPunchlists'),
          findsWidgets,
        );

        // Open Request Details
        ApiInspector.controller.selectEvent(ApiInspector.events.first.id);
        await tester.pumpAndSettle();

        expect(find.text('CALLER & UI ORIGIN'), findsOneWidget);
        expect(find.text('Copy File:Line'), findsOneWidget);
        expect(
          find.textContaining('Call Chain (UI → Controller → API)'),
          findsOneWidget,
        );
      },
    );
  });
}
