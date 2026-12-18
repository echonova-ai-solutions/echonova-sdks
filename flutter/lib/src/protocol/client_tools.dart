/// Answers `echonova.client_tool` calls from the agent.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import '../config.dart';
import 'tool_call.dart';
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

/// What a handled call returns to the agent.
sealed class ToolCallOutcome {
  const ToolCallOutcome();
}

/// The answer text for a tool the agent waits for.
final class ToolAnswer extends ToolCallOutcome {
  /// Creates the answer.
  const ToolAnswer(this.text);

  /// The handler's value: a string as is, any other value as JSON text.
  final String text;
}

/// A [ClientTool.event] call: the app gets it as an event, and the agent an
/// empty answer, because it doesn't wait.
final class ToolEventCall extends ToolCallOutcome {
  /// Creates the event call.
  const ToolEventCall(this.call);

  /// The call, for the `ToolCalled` event.
  final ToolCallRequest call;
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

  /// Whether the app has any client tool, so the RPC method is worth
  /// registering. With none, the agent gets LiveKit's "unsupported method"
  /// error straight away and carries on.
  bool get hasTools => _tools.isNotEmpty;

  /// Answers one call: a [ToolAnswer] with the answer text, or a
  /// [ToolEventCall] for a [ClientTool.event] tool. Throws
  /// [ToolCallFailure].
  Future<ToolCallOutcome> handle(String payload) async {
    if (utf8.encode(payload).length > maxRpcRequestBytes) {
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
    // `v` comes only with the first format's names; a large call has the new
    // names alone.
    if (request is! Map<String, Object?> ||
        (request.containsKey('v') && request['v'] != protocolVersion)) {
      throw const ToolCallFailure(
        RpcCodes.applicationError,
        'Unsupported request version',
      );
    }
    final call = readToolCall(request);
    if (call == null) {
      throw const ToolCallFailure(
        RpcCodes.applicationError,
        'Request has no tool name',
      );
    }
    final tool = _tools[call.name];
    if (tool == null) {
      throw ToolCallFailure(
        RpcCodes.unknownTool,
        _truncate('The app has no tool "${call.name}"'),
      );
    }
    final handler = tool.handler;
    if (handler == null) return ToolEventCall(call);
    final Object? result;
    try {
      result = await handler(call.arguments);
    } on ClientToolException catch (e) {
      throw ToolCallFailure(RpcCodes.applicationError, _truncate(e.message));
    } on Object catch (e, stack) {
      // The model reads this message: an unplanned error's text can hold
      // hosts, tokens or a stack trace, so it stays in the app's log.
      developer.log(
        'Client tool "${call.name}" failed',
        name: 'echonova_ai_flutter',
        error: e,
        stackTrace: stack,
      );
      throw ToolCallFailure(
        RpcCodes.applicationError,
        'Tool "${call.name}" failed (${e.runtimeType})',
      );
    }
    final String text;
    try {
      text = switch (result) {
        null => '',
        final String value => value,
        _ => jsonEncode(result),
      };
    } on JsonUnsupportedObjectError {
      throw ToolCallFailure(
        RpcCodes.applicationError,
        _truncate('Tool "${call.name}" returned a value that is not JSON'),
      );
    }
    if (utf8.encode(text).length > maxRpcPayloadBytes) {
      throw ToolCallFailure(
        RpcCodes.responseTooLarge,
        _truncate(
          'Tool "${call.name}" returned more than $maxRpcPayloadBytes bytes',
        ),
      );
    }
    return ToolAnswer(text);
  }

  static String _truncate(String text) => text.length <= maxMessageLength
      ? text
      : '${text.substring(0, maxMessageLength - 1)}…';
}
