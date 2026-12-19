/// The tools on an agent: the built-in ones, and the workspace tools
/// attached to it. Reads need the `agents:read` scope; changes need
/// `agents:write`, and the key's creator also needs Manage tools.
library;

import 'package:meta/meta.dart';

import '../models/agent_management.dart';
import '../operations.dart';
import '../params.dart';
import '../response.dart';
import '../transport/http_transport.dart' show ApiRequest;
import 'context.dart';

final _parseTools = modelParser(AgentToolList.fromJson, 'AgentToolList');

/// The tools on an agent: `client.agents.tools`.
///
/// Every method takes an agent ID or an agent object as `agentId`.
final class AgentTools {
  /// Internal: the client creates it.
  @internal
  AgentTools(this._context);

  final ClientContext _context;

  /// The built-in tools with whether each is on, and the workspace tools
  /// attached. Needs `agents:read`. Tool URLs and credentials are never
  /// returned here.
  Future<AgentToolList> list(Object agentId, {RequestOptions? options}) =>
      _context.call(_request(agentToolsList, agentId, options), _parseTools);

  /// [list], returning the HTTP response too.
  Future<RawResponse<AgentToolList>> listWithResponse(
    Object agentId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(_request(agentToolsList, agentId, options), _parseTools);

  /// Attaches workspace tools ([toolIds], from `tools.list`) to the agent;
  /// tools already attached stay.
  ///
  /// If any ID is unknown, nothing is attached. Needs `agents:write`, and
  /// the key's creator also needs Manage tools.
  Future<AgentToolList> attach(
    Object agentId,
    List<String> toolIds, {
    RequestOptions? options,
  }) =>
      _context.call(
          _ids(agentToolsAttach, agentId, toolIds, options), _parseTools);

  /// [attach], returning the HTTP response too.
  Future<RawResponse<AgentToolList>> attachWithResponse(
    Object agentId,
    List<String> toolIds, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _ids(agentToolsAttach, agentId, toolIds, options), _parseTools);

  /// Detaches tools from the agent; IDs that aren't attached are ignored,
  /// and the tools stay in the workspace.
  ///
  /// Needs `agents:write`, and the key's creator also needs Manage tools.
  Future<AgentToolList> detach(
    Object agentId,
    List<String> toolIds, {
    RequestOptions? options,
  }) =>
      _context.call(
          _ids(agentToolsDetach, agentId, toolIds, options), _parseTools);

  /// [detach], returning the HTTP response too.
  Future<RawResponse<AgentToolList>> detachWithResponse(
    Object agentId,
    List<String> toolIds, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _ids(agentToolsDetach, agentId, toolIds, options), _parseTools);

  ApiRequest _ids(
    Operation operation,
    Object agentId,
    List<String> toolIds,
    RequestOptions? options,
  ) =>
      _request(operation, agentId, options,
          json: {'toolIds': List<String>.of(toolIds)});

  /// Replaces what an attached tool's answer saves into the agent's state
  /// variables; `[]` removes them all.
  ///
  /// After the tool's successful call, each `path` (such as `order.status`)
  /// of its answer is saved into the state variable `variable`. Needs
  /// `agents:write`, and the key's creator also needs Manage tools. A lost
  /// response is not retried, because the change may have been made.
  Future<AgentToolList> setAssignments(
    Object agentId,
    String toolId,
    List<ToolAssignmentInput> assignments, {
    RequestOptions? options,
  }) =>
      _context.call(
        _assignments(agentId, toolId, assignments, options),
        _parseTools,
      );

  /// [setAssignments], returning the HTTP response too.
  Future<RawResponse<AgentToolList>> setAssignmentsWithResponse(
    Object agentId,
    String toolId,
    List<ToolAssignmentInput> assignments, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _assignments(agentId, toolId, assignments, options),
        _parseTools,
      );

  ApiRequest _assignments(
    Object agentId,
    String toolId,
    List<ToolAssignmentInput> assignments,
    RequestOptions? options,
  ) =>
      _context.request(
        agentToolsSetAssignments,
        path: {'agentId': agentIdOf(agentId), 'toolId': toolId},
        json: {'assignments': assignments},
        options: options,
      );

  ApiRequest _request(
    Operation operation,
    Object agentId,
    RequestOptions? options, {
    Object? json,
  }) =>
      _context.request(
        operation,
        path: {'agentId': agentIdOf(agentId)},
        json: json,
        options: options,
      );
}
