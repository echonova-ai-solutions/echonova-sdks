/// Answers `echonova.client_tool` calls from the agent.
library;

import 'dart:async';
import 'dart:convert';

import '../config.dart';
import 'wire.dart';

/// A failed tool call, turned into an RPC error for the agent.
class ToolCallFailure implements Exception {
  /// Creates the failure.
  const ToolCallFailure(this.code, this.message);

  /// An [RpcCodes] value.
  final int code;

  /// The message the agent and its model see.
  final String message;

  @override
  String toString() => 'ToolCallFailure($code, $message)';
}

/// Routes tool calls by name to the [ClientTool] handlers.
class ClientToolRouter {
  /// Builds the router. Throws [ArgumentError] for an invalid tool or a
  /// name used twice.
  ClientToolRouter(Iterable<ClientTool> tools) {
    for (final tool in tools) {
      tool.validate();
      if (_tools.containsKey(tool.name)) {
        throw ArgumentError.value(
          tool.name,
          'clientTools',
          'duplicate tool name',
        );
      }
      _tools[tool.name] = tool;
    }
  }

  final Map<String, ClientTool> _tools = {};

  /// Longest error message passed on to the agent.
  static const maxMessageLength = 500;

  /// Whether any tool has a handler, so the RPC method is worth
  /// registering. With none, the agent gets LiveKit's "unsupported method"
  /// error straight away.
  bool get hasHandlers => _tools.values.any((t) => t.handler != null);

  /// Answers one call: returns the response payload `{"result": …}`, or
  /// throws [ToolCallFailure].
  Future<String> handle(String payload) async {
    if (utf8.encode(payload).length > maxRpcPayloadBytes) {
      throw const ToolCallFailure(
        RpcCodes.requestTooLarge,
        'Request too large',
      );
    }
    final Object? request;
    try {
      request = jsonDecode(payload);
    } on FormatException {
      throw const ToolCallFailure(
        RpcCodes.applicationError,
        'Request is not JSON',
      );
    }
    if (request is! Map<String, Object?> || request['v'] != protocolVersion) {
      throw const ToolCallFailure(
        RpcCodes.applicationError,
        'Unsupported request version',
      );
    }
    final name = request['name'];
    if (name is! String) {
      throw const ToolCallFailure(
        RpcCodes.applicationError,
        'Request has no tool name',
      );
    }
    final handler = _tools[name]?.handler;
    if (handler == null) {
      throw ToolCallFailure(
        RpcCodes.unsupportedMethod,
        _truncate('The app has no handler for tool "$name"'),
      );
    }
    final params = request['parameters'];
    final Object? result;
    try {
      result = await handler(
        params is Map<String, Object?> ? params : const {},
      );
    } on ClientToolException catch (e) {
      throw ToolCallFailure(RpcCodes.applicationError, _truncate(e.message));
    } on Object catch (e) {
      // Any error from the app's handler goes back to the agent as a message
      // the model can recover from, rather than crashing the call.
      throw ToolCallFailure(RpcCodes.applicationError, _truncate(_describe(e)));
    }
    final String response;
    try {
      response = jsonEncode({'result': result});
    } on JsonUnsupportedObjectError {
      throw ToolCallFailure(
        RpcCodes.applicationError,
        _truncate('Tool "$name" returned a value that is not JSON'),
      );
    }
    if (utf8.encode(response).length > maxRpcPayloadBytes) {
      throw ToolCallFailure(
        RpcCodes.responseTooLarge,
        _truncate('Tool "$name" returned more than $maxRpcPayloadBytes bytes'),
      );
    }
    return response;
  }

  static String _describe(Object error) {
    final text = error.toString();
    const prefix = 'Exception: ';
    return text.startsWith(prefix) ? text.substring(prefix.length) : text;
  }

  static String _truncate(String text) => text.length <= maxMessageLength
      ? text
      : '${text.substring(0, maxMessageLength - 1)}…';
}
