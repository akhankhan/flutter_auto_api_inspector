/// Flutter Auto API Inspector — Automatic network monitoring, screen-based API
/// debugging, interactive JSON viewer, and In-App Debug Console for Android,
/// iOS, and Web.
library;

// Core
export 'src/core/api_inspector.dart';
export 'src/core/inspector_config.dart';
export 'src/core/inspector_controller.dart';

// Interceptors
export 'src/interceptors/dio_interceptor.dart';
export 'src/interceptors/http_interceptor.dart';

// Tracking
export 'src/tracking/caller_resolver.dart';
export 'src/tracking/duplicate_detector.dart';
export 'src/tracking/graphql_parser.dart';
export 'src/tracking/navigator_observer.dart';
export 'src/tracking/route_context.dart';
export 'src/tracking/screen_resolver.dart';
export 'src/tracking/screen_tracker.dart';

// Models
export 'src/models/api_error.dart';
export 'src/models/api_event.dart';
export 'src/models/api_request.dart';
export 'src/models/api_response.dart';
export 'src/models/caller_info.dart';
export 'src/models/console_log_entry.dart';
export 'src/models/duplicate_info.dart';
export 'src/models/graphql_info.dart';
export 'src/models/inspector_filter.dart';
export 'src/models/mock_rule.dart';
export 'src/models/replay_request.dart';
export 'src/models/websocket_event.dart';

// Services
export 'src/services/api_event_manager.dart';
export 'src/services/mock_interceptor_service.dart';
export 'src/services/performance_monitor.dart';
export 'src/services/request_replay_service.dart';
export 'src/services/request_storage.dart';
export 'src/services/sensitive_data_filter.dart';
export 'src/services/websocket_tracker.dart';

// Logger
export 'src/logger/console_logger.dart';
export 'src/logger/log_formatter.dart';

// Dashboard & Overlay UI
export 'src/dashboard/console_viewer.dart';
export 'src/dashboard/filter_panel.dart';
export 'src/dashboard/floating_button.dart';
export 'src/dashboard/inspector_dashboard.dart';
export 'src/dashboard/inspector_theme.dart';
export 'src/dashboard/json_viewer.dart';
export 'src/dashboard/mock_rules_panel.dart';
export 'src/dashboard/request_details.dart';
export 'src/dashboard/request_list.dart';
export 'src/dashboard/request_replay_editor.dart';
export 'src/dashboard/response_diff_viewer.dart';
export 'src/dashboard/response_viewer.dart';
export 'src/dashboard/waterfall_timeline.dart';
export 'src/dashboard/websocket_viewer.dart';
export 'src/overlay/inspector_overlay.dart';
export 'src/overlay/overlay_controller.dart';

// Utils
export 'src/utils/bug_report_generator.dart';
export 'src/utils/curl_generator.dart';
export 'src/utils/duration_formatter.dart';
export 'src/utils/har_exporter.dart';
export 'src/utils/json_diff.dart';
export 'src/utils/json_formatter.dart';
export 'src/utils/platform_utils.dart';
