/// Reads a client-tool call, from the RPC or from the `tool_called` event.
library;

/// One client-tool call: its id, the tool's name and the arguments.
typedef ToolCallRequest = ({
  String callId,
  String name,
  Map<String, Object?> arguments,
});

/// Reads [body] in the agent's format (`call_id`, `arguments`), falling back
/// to the first format's names (`tool_call_id`, `parameters`) that the agent
/// still sends. Returns `null` without a tool name.
ToolCallRequest? readToolCall(Map<String, Object?> body) {
  final name = body['name'];
  if (name is! String || name.isEmpty) return null;
  final callId = body['call_id'] ?? body['tool_call_id'];
  final arguments = body['arguments'] ?? body['parameters'];
  return (
    callId: callId is String ? callId : '',
    name: name,
    arguments: arguments is Map<String, Object?>
        ? arguments
        : const <String, Object?>{},
  );
}
