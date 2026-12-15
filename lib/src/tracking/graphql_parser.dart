import 'dart:convert';

import '../models/graphql_info.dart';

/// Zero-dependency parser that automatically detects GraphQL HTTP requests
/// (`POST` JSON, batched arrays, `application/graphql`, and `GET` queries),
/// extracts `operationType` & `operationName` (even for anonymous queries),
/// and parses GraphQL-level `"errors"` from HTTP `200` responses.
class GraphQlParser {
  const GraphQlParser._();

  static const int _maxStoredQueryChars = 4096;

  static final RegExp _commentRegex = RegExp(r'#[^\n\r]*');
  static final RegExp _namedOpRegex = RegExp(
    r'\b(query|mutation|subscription)\s+([A-Za-z_][A-Za-z0-9_]*)',
  );
  static final RegExp _anonOpRegex = RegExp(
    r'^\s*(query|mutation|subscription)\b',
  );
  static final RegExp _rootFieldRegex = RegExp(
    r'\{\s*(?:[A-Za-z_][A-Za-z0-9_]*\s*:\s*)?([A-Za-z_][A-Za-z0-9_]*)',
  );
  static final RegExp _gqlSyntaxHintRegex = RegExp(
    r'^\s*(?:(?:query|mutation|subscription|fragment)\b|\{\s*[A-Za-z_])',
  );

  /// Inspects an outgoing HTTP request and returns [GraphQlOperationInfo] if
  /// the request is a GraphQL call, or `null` for standard REST requests.
  static GraphQlOperationInfo? parseRequest({
    required String method,
    required String url,
    Map<String, dynamic> queryParameters = const <String, dynamic>{},
    dynamic body,
    String? contentType,
  }) {
    final uri = Uri.tryParse(url);
    final pathLower = (uri?.path ?? url).toLowerCase();
    final urlLooksGraphQl =
        pathLower.contains('graphql') || pathLower.endsWith('/gql');
    final contentTypeLower = (contentType ?? '').toLowerCase();

    // Case 1: Raw `application/graphql` body string
    if (contentTypeLower.contains('application/graphql') && body is String) {
      final parsedDoc = _parseQueryDocument(body);
      return GraphQlOperationInfo(
        operationType: parsedDoc.type,
        operationName: parsedDoc.name,
        query: _boundQuery(body),
      );
    }

    // Case 2: Decode JSON body if String
    dynamic payload = body;
    if (body is String) {
      final trimmed = body.trim();
      if (trimmed.isNotEmpty &&
          (trimmed.startsWith('{') || trimmed.startsWith('['))) {
        try {
          payload = jsonDecode(trimmed);
        } catch (_) {
          payload = body;
        }
      }
    }

    // Case 3: Batched GraphQL array (`[{query: ..., operationName: ...}, ...]`)
    if (payload is List && payload.isNotEmpty) {
      final ops = <GraphQlOperationInfo>[];
      for (final item in payload.take(20)) {
        if (item is Map) {
          final parsed = _parseMapPayload(
            item,
            urlLooksGraphQl: urlLooksGraphQl,
          );
          if (parsed != null) {
            ops.add(parsed);
          }
        }
      }
      if (ops.isNotEmpty) {
        final primary = ops.first;
        final names = ops
            .map((o) => o.operationName ?? o.operationType.label)
            .toList(growable: false);
        return GraphQlOperationInfo(
          operationType: primary.operationType,
          operationName: primary.operationName,
          query: primary.query,
          variables: primary.variables,
          isBatched: ops.length > 1,
          batchOperationNames: names,
        );
      }
    }

    // Case 4: Standard JSON Map payload (`{"query": "...", "operationName": "..."}`)
    if (payload is Map) {
      final parsed = _parseMapPayload(
        payload,
        urlLooksGraphQl: urlLooksGraphQl,
      );
      if (parsed != null) {
        return parsed;
      }
    }

    // Case 5: GET GraphQL query params (`?query=...&operationName=...`)
    if (urlLooksGraphQl && queryParameters.isNotEmpty) {
      final parsed = _parseMapPayload(
        queryParameters,
        urlLooksGraphQl: true,
      );
      if (parsed != null) {
        return parsed;
      }
    }

    return null;
  }

  /// Extracts GraphQL error messages from a response payload's `"errors"` array
  /// (handles both single object and batched array GraphQL responses).
  static List<String> extractResponseErrors(dynamic responseBody) {
    if (responseBody == null) return const <String>[];

    dynamic decoded = responseBody;
    if (responseBody is String) {
      final trimmed = responseBody.trim();
      if (trimmed.isEmpty ||
          (!trimmed.startsWith('{') && !trimmed.startsWith('['))) {
        return const <String>[];
      }
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        return const <String>[];
      }
    }

    final messages = <String>[];
    void collectFromMap(Map<dynamic, dynamic> map) {
      final errors = map['errors'];
      if (errors is! List || errors.isEmpty) return;
      for (final item in errors.take(10)) {
        if (item is Map && item['message'] != null) {
          final msg = item['message'].toString().trim();
          if (msg.isNotEmpty) messages.add(msg);
        } else if (item != null) {
          final msg = item.toString().trim();
          if (msg.isNotEmpty) messages.add(msg);
        }
      }
    }

    if (decoded is Map) {
      collectFromMap(decoded);
    } else if (decoded is List) {
      for (final item in decoded.take(20)) {
        if (item is Map) collectFromMap(item);
      }
    }

    return List<String>.unmodifiable(messages);
  }

  static GraphQlOperationInfo? _parseMapPayload(
    Map<dynamic, dynamic> map, {
    required bool urlLooksGraphQl,
  }) {
    final rawQuery = map['query'];
    final rawOpName = map['operationName'];
    final rawExtensions = map['extensions'];
    final rawVariables = map['variables'];

    final queryStr = rawQuery is String ? rawQuery.trim() : null;
    final explicitOpName = rawOpName is String && rawOpName.trim().isNotEmpty
        ? rawOpName.trim()
        : null;
    final hasPersistedQuery =
        rawExtensions is Map && rawExtensions.containsKey('persistedQuery');

    // Guard against false positives on REST search endpoints like `{"query": "shoes"}`.
    final queryLooksGraphQl = queryStr != null &&
        queryStr.isNotEmpty &&
        _looksLikeGraphQlDocument(queryStr);

    final isGraphQl = queryLooksGraphQl ||
        hasPersistedQuery ||
        (urlLooksGraphQl && (queryStr != null || explicitOpName != null)) ||
        (explicitOpName != null && queryStr != null && queryStr.isNotEmpty);

    if (!isGraphQl) {
      return null;
    }

    final parsedDoc = queryStr != null && queryStr.isNotEmpty
        ? _parseQueryDocument(queryStr)
        : const _ParsedDoc(type: GraphQlOperationType.query, name: null);

    Map<String, dynamic>? variablesMap;
    if (rawVariables is Map) {
      variablesMap = rawVariables.map((k, v) => MapEntry(k.toString(), v));
    } else if (rawVariables is String && rawVariables.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(rawVariables);
        if (decoded is Map) {
          variablesMap = decoded.map((k, v) => MapEntry(k.toString(), v));
        }
      } catch (_) {}
    }

    return GraphQlOperationInfo(
      operationType: parsedDoc.type,
      operationName: explicitOpName ?? parsedDoc.name,
      query: queryStr != null ? _boundQuery(queryStr) : null,
      variables: variablesMap,
    );
  }

  static bool _looksLikeGraphQlDocument(String query) {
    final stripped = query.replaceAll(_commentRegex, '').trim();
    if (stripped.isEmpty) return false;
    if (!_gqlSyntaxHintRegex.hasMatch(stripped)) return false;
    return stripped.contains('{') && stripped.contains('}');
  }

  static _ParsedDoc _parseQueryDocument(String rawQuery) {
    final cleaned = rawQuery.replaceAll(_commentRegex, ' ').trim();
    if (cleaned.isEmpty) {
      return const _ParsedDoc(type: GraphQlOperationType.unknown, name: null);
    }

    final namedMatch = _namedOpRegex.firstMatch(cleaned);
    if (namedMatch != null) {
      return _ParsedDoc(
        type: _parseOpType(namedMatch.group(1)),
        name: namedMatch.group(2),
      );
    }

    final anonMatch = _anonOpRegex.firstMatch(cleaned);
    final opType = anonMatch != null
        ? _parseOpType(anonMatch.group(1))
        : (cleaned.startsWith('{')
            ? GraphQlOperationType.query
            : GraphQlOperationType.unknown);

    // For anonymous operations (`query { orders { id } }` or `{ viewer { id } }`),
    // infer the root selection field name for a readable title.
    final rootMatch = _rootFieldRegex.firstMatch(cleaned);
    final inferredName = rootMatch?.group(1);

    return _ParsedDoc(type: opType, name: inferredName);
  }

  static GraphQlOperationType _parseOpType(String? keyword) {
    switch (keyword?.toLowerCase()) {
      case 'query':
        return GraphQlOperationType.query;
      case 'mutation':
        return GraphQlOperationType.mutation;
      case 'subscription':
        return GraphQlOperationType.subscription;
      default:
        return GraphQlOperationType.unknown;
    }
  }

  static String _boundQuery(String query) {
    if (query.length <= _maxStoredQueryChars) return query;
    return '${query.substring(0, _maxStoredQueryChars)}\n... [truncated]';
  }
}

class _ParsedDoc {
  const _ParsedDoc({required this.type, required this.name});

  final GraphQlOperationType type;
  final String? name;
}
