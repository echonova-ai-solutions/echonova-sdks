/// An agent's client tools, greeting presets and variables (each change
/// answers with the whole list), and its widget. Reads need the
/// `agents:read` scope, changes `agents:write`.
library;

import 'package:meta/meta.dart';

import '../models/agent_management.dart';
import '../operations.dart';
import '../params.dart';
import '../response.dart';
import '../transport/http_transport.dart' show ApiRequest, ApiResponse;
import 'context.dart';

final _parseTools =
    listParser(ClientToolDefinition.fromJson, 'ClientToolDefinition');
final _parsePresets = listParser(GreetingPreset.fromJson, 'GreetingPreset');
final _parseUsage = listParser(VariableUsage.fromJson, 'VariableUsage');
final _parseAgent = modelParser(Agent.fromJson, 'Agent');
final _parseWidgetSettings =
    modelParser(AgentWidgetSettings.fromJson, 'AgentWidgetSettings');

/// The API answers `null` for an agent that has no widget yet.
AgentWidgetSettings? _parseWidget(ApiResponse response) =>
    response.data == null ? null : _parseWidgetSettings(response);

ApiRequest _request(
  ClientContext context,
  Operation operation,
  Object agentId,
  RequestOptions? options, {
  Map<String, String> path = const {},
  Object? json,
}) =>
    context.request(
      operation,
      path: {'agentId': agentIdOf(agentId), ...path},
      json: json,
      options: options,
    );

Map<String, Object> _toolBody({
  required String? name,
  required String? description,
  required List<ClientToolParameterInput>? parameters,
  required bool? expectsResponse,
  required double? timeoutSeconds,
  required List<ToolAssignmentInput>? assignments,
}) =>
    compact({
      'name': name,
      'description': description,
      'parameters': parameters,
      'expectsResponse': expectsResponse,
      'timeoutSeconds': timeoutSeconds,
      'assignments': assignments,
    });

/// The tools your app runs during a call: `client.agents.clientTools`.
///
/// Every method takes an agent ID or an agent object as `agentId`.
final class AgentClientTools {
  /// Internal: the client creates it.
  @internal
  AgentClientTools(this._context);

  final ClientContext _context;

  /// The tools your app runs during a call: the agent asks your app over the
  /// call's room. Needs `agents:read`.
  Future<List<ClientToolDefinition>> list(
    Object agentId, {
    RequestOptions? options,
  }) =>
      _context.call(_request(_context, agentClientToolsList, agentId, options),
          _parseTools);

  /// [list], returning the HTTP response too.
  Future<RawResponse<List<ClientToolDefinition>>> listWithResponse(
    Object agentId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _request(_context, agentClientToolsList, agentId, options),
          _parseTools);

  /// Adds a tool your app runs, and gets the agent's whole list of client
  /// tools back.
  ///
  /// [name] must not be used by another of the agent's tools. [description]
  /// tells the model when to use it. With [expectsResponse] `false` the
  /// agent goes on at once; otherwise it waits [timeoutSeconds] for the
  /// answer. [assignments] save answer fields into the agent's state
  /// variables. Needs `agents:write`, and the key's creator also needs
  /// Manage tools. A lost response is not retried, because the tool may
  /// have been added.
  Future<List<ClientToolDefinition>> create(
    Object agentId, {
    required String name,
    required String description,
    required List<ClientToolParameterInput> parameters,
    bool? expectsResponse,
    double? timeoutSeconds,
    List<ToolAssignmentInput>? assignments,
    RequestOptions? options,
  }) =>
      _context.call(
        _create(agentId, name, description, parameters, expectsResponse,
            timeoutSeconds, assignments, options),
        _parseTools,
      );

  /// [create], returning the HTTP response too.
  Future<RawResponse<List<ClientToolDefinition>>> createWithResponse(
    Object agentId, {
    required String name,
    required String description,
    required List<ClientToolParameterInput> parameters,
    bool? expectsResponse,
    double? timeoutSeconds,
    List<ToolAssignmentInput>? assignments,
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _create(agentId, name, description, parameters, expectsResponse,
            timeoutSeconds, assignments, options),
        _parseTools,
      );

  ApiRequest _create(
    Object agentId,
    String name,
    String description,
    List<ClientToolParameterInput> parameters,
    bool? expectsResponse,
    double? timeoutSeconds,
    List<ToolAssignmentInput>? assignments,
    RequestOptions? options,
  ) =>
      _request(_context, agentClientToolsCreate, agentId, options,
          json: _toolBody(
            name: name,
            description: description,
            parameters: parameters,
            expectsResponse: expectsResponse,
            timeoutSeconds: timeoutSeconds,
            assignments: assignments,
          ));

  /// Changes the client tool [name], and gets the whole list back. Fields
  /// left out keep their value.
  ///
  /// [newName] renames it. Needs `agents:write`, and the key's creator also
  /// needs Manage tools. A lost response is not retried, because the change
  /// may have been made.
  Future<List<ClientToolDefinition>> update(
    Object agentId,
    String name, {
    String? newName,
    String? description,
    List<ClientToolParameterInput>? parameters,
    bool? expectsResponse,
    double? timeoutSeconds,
    List<ToolAssignmentInput>? assignments,
    RequestOptions? options,
  }) =>
      _context.call(
        _update(agentId, name, newName, description, parameters,
            expectsResponse, timeoutSeconds, assignments, options),
        _parseTools,
      );

  /// [update], returning the HTTP response too.
  Future<RawResponse<List<ClientToolDefinition>>> updateWithResponse(
    Object agentId,
    String name, {
    String? newName,
    String? description,
    List<ClientToolParameterInput>? parameters,
    bool? expectsResponse,
    double? timeoutSeconds,
    List<ToolAssignmentInput>? assignments,
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _update(agentId, name, newName, description, parameters,
            expectsResponse, timeoutSeconds, assignments, options),
        _parseTools,
      );

  ApiRequest _update(
    Object agentId,
    String name,
    String? newName,
    String? description,
    List<ClientToolParameterInput>? parameters,
    bool? expectsResponse,
    double? timeoutSeconds,
    List<ToolAssignmentInput>? assignments,
    RequestOptions? options,
  ) =>
      _request(_context, agentClientToolsUpdate, agentId, options,
          path: {'name': name},
          json: _toolBody(
            name: newName,
            description: description,
            parameters: parameters,
            expectsResponse: expectsResponse,
            timeoutSeconds: timeoutSeconds,
            assignments: assignments,
          ));

  /// Removes the client tool [name], and gets the whole list back; calls
  /// already running keep theirs.
  ///
  /// Needs `agents:write`, and the key's creator also needs Manage tools.
  Future<List<ClientToolDefinition>> remove(
    Object agentId,
    String name, {
    RequestOptions? options,
  }) =>
      _context.call(
          _request(_context, agentClientToolsRemove, agentId, options,
              path: {'name': name}),
          _parseTools);

  /// [remove], returning the HTTP response too.
  Future<RawResponse<List<ClientToolDefinition>>> removeWithResponse(
    Object agentId,
    String name, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _request(_context, agentClientToolsRemove, agentId, options,
              path: {'name': name}),
          _parseTools);
}

/// The saved opening lines: `client.agents.greetingPresets`.
///
/// Every method takes an agent ID or an agent object as `agentId`.
final class AgentGreetingPresets {
  /// Internal: the client creates it.
  @internal
  AgentGreetingPresets(this._context);

  final ClientContext _context;

  /// The saved opening lines, one text per language, with the default
  /// marked. Needs `agents:read`.
  Future<List<GreetingPreset>> list(Object agentId,
          {RequestOptions? options}) =>
      _context.call(
          _request(_context, agentGreetingPresetsList, agentId, options),
          _parsePresets);

  /// [list], returning the HTTP response too.
  Future<RawResponse<List<GreetingPreset>>> listWithResponse(
    Object agentId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _request(_context, agentGreetingPresetsList, agentId, options),
          _parsePresets);

  /// Creates or replaces the preset [key], and gets the whole list back.
  ///
  /// [texts] is the opening line per language, such as
  /// `{'ar': 'أهلا {{ customer_name }}'}`, sent as given; `{{ variables }}`
  /// are filled at the start of the call. [isDefault] uses it when a start
  /// call names no opening; a new default clears the old one. Start calls
  /// name it by [key]. Needs `agents:write`. A lost response is not retried,
  /// because it may have been saved.
  Future<List<GreetingPreset>> put(
    Object agentId,
    String key, {
    required Map<String, String> texts,
    bool? isDefault,
    RequestOptions? options,
  }) =>
      _context.call(
          _put(agentId, key, texts, isDefault, options), _parsePresets);

  /// [put], returning the HTTP response too.
  Future<RawResponse<List<GreetingPreset>>> putWithResponse(
    Object agentId,
    String key, {
    required Map<String, String> texts,
    bool? isDefault,
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _put(agentId, key, texts, isDefault, options), _parsePresets);

  ApiRequest _put(
    Object agentId,
    String key,
    Map<String, String> texts,
    bool? isDefault,
    RequestOptions? options,
  ) =>
      _request(_context, agentGreetingPresetsPut, agentId, options,
          path: {'key': key},
          json: compact({'texts': texts, 'isDefault': isDefault}));

  /// Removes the preset [key], and gets the whole list back. Needs
  /// `agents:write`.
  ///
  /// A later start call that names it fails with `preset_not_found`.
  Future<List<GreetingPreset>> remove(
    Object agentId,
    String key, {
    RequestOptions? options,
  }) =>
      _context.call(
          _request(_context, agentGreetingPresetsRemove, agentId, options,
              path: {'key': key}),
          _parsePresets);

  /// [remove], returning the HTTP response too.
  Future<RawResponse<List<GreetingPreset>>> removeWithResponse(
    Object agentId,
    String key, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _request(_context, agentGreetingPresetsRemove, agentId, options,
              path: {'key': key}),
          _parsePresets);
}

/// Where the agent's variables are used, and renaming them:
/// `client.agents.variables`.
///
/// Every method takes an agent ID or an agent object as `agentId`.
final class AgentVariables {
  /// Internal: the client creates it.
  @internal
  AgentVariables(this._context);

  final ClientContext _context;

  /// Every declared variable of the agent, with the places that use it.
  /// Needs `agents:read`.
  ///
  /// Read it before [rename]: workspace tools are shared, so a rename
  /// doesn't change them.
  Future<List<VariableUsage>> usage(Object agentId,
          {RequestOptions? options}) =>
      _context.call(_request(_context, agentVariablesUsage, agentId, options),
          _parseUsage);

  /// [usage], returning the HTTP response too.
  Future<RawResponse<List<VariableUsage>>> usageWithResponse(
    Object agentId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _request(_context, agentVariablesUsage, agentId, options),
          _parseUsage);

  /// Renames the variable [name] to [to], and gets the agent back.
  ///
  /// Every `{{ name }}` in the agent's instructions, openings, client tools
  /// and workflow draft is rewritten; workspace tools are not ([usage] names
  /// the ones that use it). An archived agent can't be changed. Needs
  /// `agents:write`. A lost response is not retried, because it may have
  /// been renamed.
  Future<Agent> rename(
    Object agentId,
    String name, {
    required String to,
    RequestOptions? options,
  }) =>
      _context.call(_rename(agentId, name, to, options), _parseAgent);

  /// [rename], returning the HTTP response too.
  Future<RawResponse<Agent>> renameWithResponse(
    Object agentId,
    String name, {
    required String to,
    RequestOptions? options,
  }) =>
      _context.callRaw(_rename(agentId, name, to, options), _parseAgent);

  ApiRequest _rename(
    Object agentId,
    String name,
    String to,
    RequestOptions? options,
  ) =>
      _request(_context, agentVariablesRename, agentId, options,
          path: {'name': name}, json: {'to': to});
}

/// The agent's website widget settings: `client.agents.widget`.
///
/// Takes an agent ID or an agent object as `agentId`.
final class AgentWidget {
  /// Internal: the client creates it.
  @internal
  AgentWidget(this._context);

  final ClientContext _context;

  /// The agent's website widget settings, or `null` when it has no widget
  /// yet. Needs `agents:read`.
  ///
  /// [AgentWidgetSettings.publicId] is what the embed snippet and
  /// `widgets.createTicket` take.
  Future<AgentWidgetSettings?> get(Object agentId, {RequestOptions? options}) =>
      _context.call(
          _request(_context, agentWidgetGet, agentId, options), _parseWidget);

  /// [get], returning the HTTP response too.
  Future<RawResponse<AgentWidgetSettings?>> getWithResponse(
    Object agentId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _request(_context, agentWidgetGet, agentId, options), _parseWidget);
}
