import 'package:flutter/foundation.dart';

/// GraphQL operation category parsed from an intercepted HTTP request.
enum GraphQlOperationType {
  query,
  mutation,
  subscription,
  unknown,
}

extension GraphQlOperationTypeX on GraphQlOperationType {
  /// Lowercase GraphQL keyword (`query`, `mutation`, `subscription`, or `graphql`).
  String get label {
    switch (this) {
      case GraphQlOperationType.query:
        return 'query';
      case GraphQlOperationType.mutation:
        return 'mutation';
      case GraphQlOperationType.subscription:
        return 'subscription';
      case GraphQlOperationType.unknown:
        return 'graphql';
    }
  }

  /// Compact uppercase badge label for request list chips.
  String get shortBadge {
    switch (this) {
      case GraphQlOperationType.query:
        return 'GQL Q';
      case GraphQlOperationType.mutation:
        return 'GQL M';
      case GraphQlOperationType.subscription:
        return 'GQL S';
      case GraphQlOperationType.unknown:
        return 'GQL';
    }
  }
}

/// Structured GraphQL metadata automatically extracted from an HTTP request
/// and its corresponding GraphQL JSON response.
@immutable
class GraphQlOperationInfo {
  const GraphQlOperationInfo({
    required this.operationType,
    this.operationName,
    this.query,
    this.variables,
    this.isBatched = false,
    this.batchOperationNames = const <String>[],
    this.graphQlErrors = const <String>[],
  });

  /// Operation kind (`query`, `mutation`, `subscription`, or `unknown`).
  final GraphQlOperationType operationType;

  /// Parsed operation name (e.g. `GetOrders`, `UpdateProfile`), or the root
  /// selection field for anonymous queries.
  final String? operationName;

  /// Raw GraphQL query document (bounded for memory safety).
  final String? query;

  /// Masked GraphQL variables map if present on the request.
  final Map<String, dynamic>? variables;

  /// True when this request carries a batched JSON array of GraphQL operations.
  final bool isBatched;

  /// Operation names contained in a batched GraphQL request.
  final List<String> batchOperationNames;

  /// GraphQL error messages extracted from the response `"errors"` array
  /// (GraphQL servers often return HTTP `200 OK` alongside GraphQL errors).
  final List<String> graphQlErrors;

  /// True when the response payload reported one or more GraphQL errors.
  bool get hasErrors => graphQlErrors.isNotEmpty;

  /// Clean, human-readable operation title shown in place of `/graphql`
  /// (e.g. `query GetOrders`, `mutation UpdateProfile`, or `batch (2): ...`).
  String get displayTitle {
    if (isBatched && batchOperationNames.length > 1) {
      final preview = batchOperationNames.take(2).join(', ');
      final extra = batchOperationNames.length > 2
          ? ' +${batchOperationNames.length - 2}'
          : '';
      return 'batch (${batchOperationNames.length}): $preview$extra';
    }
    final name = operationName?.trim();
    if (name != null && name.isNotEmpty) {
      return '${operationType.label} $name';
    }
    return '${operationType.label} (anonymous)';
  }

  /// Stable key for grouping/comparing calls of the same GraphQL operation.
  String get operationKey {
    if (isBatched && batchOperationNames.isNotEmpty) {
      return 'GQL batch:${batchOperationNames.join(',')}';
    }
    return 'GQL ${operationType.label} ${operationName ?? 'anonymous'}';
  }

  GraphQlOperationInfo copyWith({
    GraphQlOperationType? operationType,
    String? operationName,
    String? query,
    Map<String, dynamic>? variables,
    bool? isBatched,
    List<String>? batchOperationNames,
    List<String>? graphQlErrors,
  }) {
    return GraphQlOperationInfo(
      operationType: operationType ?? this.operationType,
      operationName: operationName ?? this.operationName,
      query: query ?? this.query,
      variables: variables ?? this.variables,
      isBatched: isBatched ?? this.isBatched,
      batchOperationNames: batchOperationNames ?? this.batchOperationNames,
      graphQlErrors: graphQlErrors ?? this.graphQlErrors,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'operationType': operationType.label,
        if (operationName != null) 'operationName': operationName,
        'displayTitle': displayTitle,
        if (isBatched) 'isBatched': true,
        if (batchOperationNames.isNotEmpty)
          'batchOperationNames': batchOperationNames,
        if (variables != null && variables!.isNotEmpty) 'variables': variables,
        if (graphQlErrors.isNotEmpty) 'errors': graphQlErrors,
      };
}
