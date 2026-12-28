# Flutter Auto API Inspector

[![pub package](https://img.shields.io/pub/v/flutter_auto_api_inspector.svg)](https://pub.dev/packages/flutter_auto_api_inspector)
[![pub points](https://img.shields.io/pub/points/flutter_auto_api_inspector)](https://pub.dev/packages/flutter_auto_api_inspector/score)
[![likes](https://img.shields.io/pub/likes/flutter_auto_api_inspector)](https://pub.dev/packages/flutter_auto_api_inspector/score)
[![Live Demo](https://img.shields.io/badge/Live%20Web%20Demo-Try%20in%20Browser-2563EB?logo=flutter&logoColor=white)](https://akhankhan.github.io/flutter_auto_api_inspector/)
[![CI](https://github.com/akhankhan/flutter_auto_api_inspector/actions/workflows/ci.yml/badge.svg)](https://github.com/akhankhan/flutter_auto_api_inspector/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://opensource.org/licenses/MIT)

**One Package. Complete API Visibility.**

`flutter_auto_api_inspector` is a zero-jank, **all-in-one Flutter Network & Real-Time Debugging Suite** across **Android, iOS, Web, and Desktop** — combining automatic **Screen + Controller (`file:line`) origin tracking**, **API Mocking & Chaos Mode**, **Duplicate Call Detection**, **1-Tap Request Replay / Edit (Mini Postman)**, **Response Diff Viewer**, **GraphQL Smart Parsing**, **Network Waterfall Timeline**, **WebSocket Inspector**, **QA Bug Report & HAR 1.2 Export**, and a **Live In-App Debug Console** with **zero extra runtime dependencies**.

<p align="center">
  <a href="https://akhankhan.github.io/flutter_auto_api_inspector/">
    <strong>🚀 Try the Interactive Live Web Demo in Your Browser →</strong>
  </a>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/akhankhan/flutter_auto_api_inspector/main/doc/screenshots/mobile_emulators_demo.gif" alt="Android 17 Emulator and iPhone 17 Pro Simulator Live Walkthrough" width="100%" />
</p>

---

## Mobile Visual Tour (Android 17 & iPhone 17 Pro)

| Mobile Dashboard & Live KPIs | Screen Grouping + Prefetch Badge |
| :---: | :---: |
| <img src="https://raw.githubusercontent.com/akhankhan/flutter_auto_api_inspector/main/doc/screenshots/mobile_dashboard.png" alt="Mobile Dashboard and KPIs on Android and iOS" width="100%" /> | <img src="https://raw.githubusercontent.com/akhankhan/flutter_auto_api_inspector/main/doc/screenshots/mobile_screens_prefetch.png" alt="Screen-Wise API Grouping and Prefetch Badges on Android and iOS" width="100%" /> |
| **Virtualized JSON Tree & Token Masking** | **Live In-App Debug Console** |
| <img src="https://raw.githubusercontent.com/akhankhan/flutter_auto_api_inspector/main/doc/screenshots/mobile_json_masked.png" alt="JSON Tree Viewer and Sensitive Masking on Android and iOS" width="100%" /> | <img src="https://raw.githubusercontent.com/akhankhan/flutter_auto_api_inspector/main/doc/screenshots/mobile_console.png" alt="In-App Debug Console on Android and iOS" width="100%" /> |

---

## Web & Desktop Side-Panel Tour

<p align="center">
  <img src="https://raw.githubusercontent.com/akhankhan/flutter_auto_api_inspector/main/doc/screenshots/demo.gif" alt="Web and Desktop Side-Panel Walkthrough" width="100%" />
</p>

| Web & Desktop Side-Panel Dashboard | Screen-Wise API Grouping + Prefetch Badge |
| :---: | :---: |
| <img src="https://raw.githubusercontent.com/akhankhan/flutter_auto_api_inspector/main/doc/screenshots/web_side_panel.png" alt="Dashboard & Web Side Panel" width="100%" /> | <img src="https://raw.githubusercontent.com/akhankhan/flutter_auto_api_inspector/main/doc/screenshots/screens_grouping.png" alt="Screen-Wise API Grouping" width="100%" /> |

---

## Why `flutter_auto_api_inspector`? (Feature Comparison)

| Feature | `flutter_auto_api_inspector` | Alice | Chucker Flutter | Talker |
| --- | :---: | :---: | :---: | :---: |
| **Screen-Wise Grouping + Smart Prefetch Badges** | ✅ | ❌ | ❌ | ❌ |
| **Auto Controller + UI Caller Chain (`file:line`)** | ✅ | ❌ | ❌ | ❌ |
| **Duplicate / Redundant Call Detector (`2x Duplicate`)** | ✅ | ❌ | ❌ | ❌ |
| **1-Tap Request Replay & Edit (Mini Postman)** | ✅ | ❌ | ❌ | ❌ |
| **API Mocking & Chaos Mode (`401 / 500 / Offline / Delay`)** | ✅ | ❌ | ❌ | ❌ |
| **Response Diff Viewer (Compare 2 Calls)** | ✅ | ❌ | ❌ | ❌ |
| **GraphQL Smart Detection (`operationName` + Errors)** | ✅ | ❌ | ❌ | ❌ |
| **Network Waterfall Timeline** | ✅ | ❌ | ❌ | ❌ |
| **WebSocket / Real-Time Traffic Tab** | ✅ | ❌ | ❌ | ❌ |
| **1-Tap QA Bug Report + Standard HAR 1.2 Export** | ✅ | ❌ | Share only | Logs only |
| **Virtualized 60–120 FPS JSON Tree + Auto Masking** | ✅ | Basic | Basic | Basic |
| **Web & Desktop Docked Side-Panel + Mobile Full-Screen** | ✅ | Mobile | Mobile | Both |
| **Dio + `package:http` + `dart:io` Support** | ✅ | ✅ | ✅ | Dio only |

---

## Key Features

- **API Mocking & Chaos Mode (`v1.5.0`)**:
  - Test `401` token refresh, `500` server errors, `404` states, `+3s` slow loading shimmers, offline mode, or custom mock JSON responses directly inside your running app — works across both **Dio** and **`package:http`**, with 1-tap **`Mock`** presets and an active banner with **Disable All** (100% OFF in release builds).
- **1-Tap QA Bug Report & HAR 1.2 Export (`v1.5.0`)**:
  - Tap **`Bug Report`** in Request Details to copy a sensitive-masked Markdown report (Screen + Controller `file:line` + Status + Error + Request/Response + cURL) ready for Slack, Jira, GitHub, or WhatsApp — or tap **`Export HAR 1.2`** in Settings to open full sessions in Chrome DevTools, Postman, or Charles Proxy.
- **Network Waterfall Timeline (`v1.5.0`)**:
  - Visualize parallel vs sequential API calls on a chronological Gantt timeline with per-screen filtering, total load span, and max concurrency metrics.
- **WebSocket / Real-Time Traffic Inspector (`v1.5.0`)**:
  - Inspect `CONNECTED`, `↑ SENT`, `↓ RECEIVED`, `ERROR`, and `CLOSED` frames in the dedicated **`Sockets`** tab via `ApiInspector.openWebSocketSession(url)` or `wrapStream()` — with automatic token masking and expandable JSON payloads.
- **Response Diff Viewer — Compare 2 Calls (`v1.4.0`)**:
  - Tap **`Diff`** in Request Details to automatically compare two calls of the **same endpoint or GraphQL operation** (or swap/pick any two captured requests).
  - Color-highlights every **Added (`+`)**, **Removed (`-`)**, and **Changed (`~`)** JSON field alongside status, latency, and payload size deltas, live search, a **Changes Only** filter, and 1-tap **Copy Diff**.
- **GraphQL Smart Detection (`v1.4.0`)**:
  - Automatically parses GraphQL `query`, `mutation`, `subscription`, batched requests, and anonymous root fields so request lists display **`query GetOrders`** / **`mutation UpdateProfile`** instead of generic `POST /graphql`.
  - Includes a **`GraphQL`** filter chip, a dedicated **GRAPHQL OPERATION** detail card with **Copy Query**, and **`GQL Error`** badges when HTTP `200` responses contain GraphQL `"errors"`.
- **Duplicate / Redundant API Call Detector (`v1.3.0`)**:
  - Automatically catches accidental duplicate API calls (e.g., `build()` side-effects, double-taps, or redundant listeners) fired with the same method, normalized query params, and canonical JSON body within a configurable sliding window (default `3s`).
  - Highlights redundant calls with amber **`2x Duplicate` / `3x Duplicate`** badges, a live **Duplicates KPI & Dashboard Alert Banner**, a **Duplicates** quick-filter chip, **`View Original`** jump links, and `[DUPLICATE]` console warnings — combined with **Screen + Controller.method()** tracking to pinpoint the exact line of code!
- **1-Tap Request Replay & Edit (Mini Postman inside App) (`v1.3.0`)**:
  - Tap **`Replay`** on any captured request to immediately resend it without leaving your app or opening Postman, or tap **`Edit & Replay`** to edit the **HTTP method, URL, Query Params, Headers, and JSON Body** (with live JSON validation & auto-formatting) and inspect the fresh response instantly.
  - **Security-first replay**: Sensitive headers (`Authorization`, `Cookie`) and masked JSON fields stay displayed as `***MASKED***` in the editor while transparently reusing original in-memory session values on send unless explicitly edited.
- **Automatic Controller & UI Caller Origin Tracking (`v1.2.0`)**:
  - Automatically identifies **which Controller / Bloc / Cubit / ViewModel** (`PunchListController.getLists`) AND **which UI Widget** (`PunchListScreen.initState`) triggered every HTTP call — even through shared `ApiProvider` / `Repository` wrappers!
  - Prints **1-click IDE jump links** (`package:my_app/controllers/order_controller.dart:112:24`) in VS Code & Android Studio Debug Console and renders the full `UI → Controller → API` call chain in Request Details.
- **Screen-Wise API Grouping & Smart Prefetch Resolution**:
  - Automatically tracks Flutter navigation via `ApiInspector.navigatorObserver` (plus tabs via `ApiInspector.setCurrentScreen()`).
  - Captures route context at request *start* time so late responses stay bound to the originating screen even if the user navigates away.
  - **3-Level Prefetch Priority Chain**: Per-request override (`ApiInspector.screenOptions` / `ApiInspector.withScreen`) → URL mapping rules (`screenRules`) → Active Route, complete with a **`Prefetched from <Screen>`** badge!
- **Multi-Client, Non-Blocking Interception**:
  - **Mode A (Dio)**: `ApiInspector.attachDio(dio)`
  - **Mode B (`package:http`)**: `ApiInspector.attachHttp(http.Client())` (uses a non-blocking passive stream tee — `0ms` header delay!)
  - **Mode C (Managed Dio)**: `ApiInspector.createDio()`
  - **Optional Zero-Config Mobile (`dart:io`)**: `enableHttpOverrides: true` captures unattached `dart:io` calls on Android/iOS/Desktop (cleanly ignored on Web).
- **IDE Debug Console + In-App Debug Console**:
  - Clean, colorized logs in VS Code / Android Studio Debug Console with O(maxChars) bounded previews.
  - Built-in **Console Tab** inside the In-App Inspector displaying live API logs, screen transitions, `print()` (via `runWithConsoleCapture`), and custom `ApiInspector.log(...)` messages — even on standalone QA/TestFlight devices without a laptop!
- **60–120 FPS Virtualized JSON Tree Viewer**:
  - Flat virtualized `ListView.builder` renders multi-thousand-line JSON responses smoothly without UI freezes.
  - Collapsible/expandable objects and arrays, live key/value search with match counter, **Tree / Raw** toggle, **Copy JSON**, and one-tap **Copy cURL**.
- **Security-First & Release-Safe**:
  - Automatically disabled in release builds (`enabled: kDebugMode`) — zero UI, zero logging, zero overhead in production APKs/IPAs.
  - Recursive masking for sensitive headers (`Authorization`, `Cookie`, `Set-Cookie`, `X-Api-Key`) and JSON/query keys (`password`, `token`, `access_token`, `refresh_token`, etc.) across memory, console, cURL, and JSON exports.

---

## Quick Start

### 1. Install

```bash
flutter pub add flutter_auto_api_inspector
```

### 2. Initialize once in `main()`

```dart
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_auto_api_inspector/flutter_auto_api_inspector.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  ApiInspector.initialize(
    config: const ApiInspectorConfig(
      enabled: kDebugMode, // Automatically OFF in Release builds!
      showConsoleLogs: true,
      enableScreenTracking: true,
      enableDashboard: true,
      showFloatingButton: true,
      maxRequests: 500,
      slowRequestThreshold: Duration(milliseconds: 1000),
    ),
  );

  // Optional: mirror standard print() calls into the In-App Console tab
  ApiInspector.runWithConsoleCapture(() {
    runApp(const MyApp());
  });
}
```

### 3. Attach Overlay & NavigatorObserver to `MaterialApp`

```dart
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      builder: ApiInspector.builder,
      navigatorObservers: [ApiInspector.navigatorObserver],
      home: const HomeScreen(),
    );
  }
}
```

### 4. Connect Your HTTP Client

```dart
// Mode A: Attach to an existing Dio instance
final dio = Dio();
ApiInspector.attachDio(dio);

// Mode B: Wrap package:http Client
final httpClient = ApiInspector.attachHttp(http.Client());

// Mode C: Create a package-managed Dio client
final managedDio = ApiInspector.createDio(
  BaseOptions(baseUrl: 'https://api.example.com'),
);
```

### 5. Prefetched / Pre-loaded APIs (3-Level Screen Priority)

When `HomeScreen` prefetches data for `ProfileScreen` or `OrdersScreen`, the inspector resolves the owning screen using a deterministic 3-level priority chain and displays a **`Prefetched from HomeScreen`** badge:

1. **Priority 1 — Per-request override** (100% accurate, works for shared endpoints):
   ```dart
   // With Dio:
   await dio.get(
     '/api/profile',
     options: ApiInspector.screenOptions('ProfileScreen'),
   );

   // With package:http, Dio, or dart:io (Zone-scoped):
   await ApiInspector.withScreen(
     'ProfileScreen',
     () => httpClient.get(Uri.parse('https://api.example.com/api/profile')),
   );
   ```
2. **Priority 2 — URL-to-Screen rules** (automatic zero-repetition mapping):
   ```dart
   ApiInspector.initialize(
     config: const ApiInspectorConfig(
       screenRules: {
         '/api/profile': 'ProfileScreen',
         '/api/orders/*/items': 'OrderDetailScreen',
       },
     ),
   );
   ```
3. **Priority 3 (Default) — Active Route** from `ApiInspector.navigatorObserver` / `ApiInspector.setCurrentScreen()`.

### 6. Optional: Tabs, Nested Navigators & GoRouter

```dart
// For BottomNavigationBar / IndexedStack tabs:
ApiInspector.setCurrentScreen('OrdersTab');

// For GoRouter or nested navigators:
final shellObserver = ApiInspector.createNavigatorObserver(
  navigatorName: 'OrdersShell',
);
```

### 7. Optional: API Mocking / Chaos Mode, WebSockets & Exports

```dart
// Force a 401 Unauthorized on /api/orders to test token refresh immediately:
ApiInspector.addMockRule(
  MockRule.forceStatus(
    id: 'test_401',
    urlPattern: '/api/orders',
    statusCode: 401,
  ),
);

// Track real-time WebSocket or Socket.IO frames in the Sockets tab:
final ws = ApiInspector.openWebSocketSession('wss://api.example.com/ws');
ws.send({'event': 'subscribe', 'channel': 'orders'});
ws.receive({'event': 'order:updated', 'status': 'shipped'});

// Generate a 1-tap QA Bug Report or Chrome/Postman HAR 1.2 archive:
final bugMarkdown = ApiInspector.generateBugReport(ApiInspector.events.first);
final har12Json = ApiInspector.exportHistoryAsHar();
```

---

## Sensitive Data Masking

Sensitive fields are masked automatically before storage, console output, cURL generation, and JSON export:

```dart
ApiInspector.initialize(
  config: const ApiInspectorConfig(
    sensitiveHeaders: ['authorization', 'cookie', 'set-cookie', 'x-api-key'],
    sensitiveKeys: ['password', 'token', 'access_token', 'refresh_token'],
  ),
);
```

---

## Platform Support

| Platform | Status | Notes |
| --- | --- | --- |
| **Android** | Full | Full-screen inspector + draggable floating pill + optional `HttpOverrides` |
| **iOS** | Full | Full-screen inspector + draggable floating pill + optional `HttpOverrides` |
| **Web** | Full | Docked side-panel on wide viewports (host app stays interactive!) + full-screen on mobile web |
| **macOS / Windows / Linux** | Full | Responsive side-panel & split-view inspection |

---

## License

MIT License — Copyright (c) 2026 Muhammad Abid. See [LICENSE](LICENSE) for details.
