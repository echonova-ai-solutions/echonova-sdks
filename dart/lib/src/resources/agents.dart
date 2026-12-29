/// Agents: widget tickets, agent management and agent sessions, called
/// from your server.
library;

import 'package:meta/meta.dart';

import '../errors.dart';
import '../models/agent_management.dart';
import '../models/agents.dart';
import '../models/enums.dart';
import '../operations.dart';
import '../pagination.dart';
import '../params.dart';
import '../response.dart';
import '../transport/http_transport.dart' show ApiRequest, ApiResponse;
import 'agent_conversations.dart';
import 'agent_knowledge.dart';
import 'agent_settings.dart';
import 'agent_tools.dart';
import 'agent_workflow.dart';
import 'context.dart';

final _parseTicket = modelParser(WidgetTicket.fromJson, 'WidgetTicket');
final _parseStarted =
    modelParser(StartedAgentSession.fromJson, 'StartedAgentSession');
final _parseDetail = modelParser(AgentSessionDetail.fromJson, 'AgentSession');
final _parseAgent = modelParser(Agent.fromJson, 'Agent');
final _parseComparison =
    modelParser(AgentComparison.fromJson, 'AgentComparison');
final _parseActive =
    listParser(ActiveAgentSession.fromJson, 'ActiveAgentSession');

/// Website widgets: `client.widgets`.
final class Widgets {
  /// Internal: the client creates it.
  @internal
  Widgets(this._context);

  final ClientContext _context;

  /// Mints a ticket that lets one visitor open a private widget. Call it
  /// from your server, and hand the ticket to that visitor's browser.
  ///
  /// * [publicId]: the widget ID from the widget settings (`wdg_…`).
  /// * [user]: the signed-in visitor the ticket is for.
  /// * [channel]: restricts the ticket to voice or chat; both when unset.
  /// * [ttlSeconds]: how long the ticket stays valid, 60 to 900 (the API's
  ///   default is 300). It works once.
  /// * [variables], [firstMessage]: for the session the ticket starts, as in
  ///   [AgentSessions.start].
  Future<WidgetTicket> createTicket(
    String publicId, {
    WidgetUser? user,
    AgentChannel? channel,
    int? ttlSeconds,
    Map<String, Object>? variables,
    FirstMessage? firstMessage,
    RequestOptions? options,
  }) =>
      _context.call(
        _request(publicId, user, channel, ttlSeconds, variables, firstMessage,
            options),
        _parseTicket,
      );

  /// [createTicket], returning the HTTP response too.
  Future<RawResponse<WidgetTicket>> createTicketWithResponse(
    String publicId, {
    WidgetUser? user,
    AgentChannel? channel,
    int? ttlSeconds,
    Map<String, Object>? variables,
    FirstMessage? firstMessage,
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _request(publicId, user, channel, ttlSeconds, variables, firstMessage,
            options),
        _parseTicket,
      );

  ApiRequest _request(
    String publicId,
    WidgetUser? user,
    AgentChannel? channel,
    int? ttlSeconds,
    Map<String, Object>? variables,
    FirstMessage? firstMessage,
    RequestOptions? options,
  ) {
    if (publicId.trim().isEmpty) {
      throw UsageException(
        'publicId is the widget ID from the widget settings (it starts with '
        'wdg_)',
      );
    }
    return _context.request(
      widgetsCreateTicket,
      path: {'publicId': publicId},
      json: compact({
        'user': user?.toJson(),
        'channel': channel?.value,
        'ttlSeconds': ttlSeconds,
        'variables': variables,
        'first_message': firstMessage?.toJson(),
      }),
      options: options,
    );
  }
}

/// Agents: `client.agents`.
///
/// Every method that takes an `agentId` also takes an agent object
/// ([AgentSummary] or [Agent]). Reads need the `agents:read` scope, changes
/// `agents:write`.
final class Agents {
  /// Internal: the client creates it.
  @internal
  Agents(this._context)
      : sessions = AgentSessions._(_context),
        conversations = AgentConversations(_context),
        testRuns = AgentTestRuns(_context),
        knowledge = AgentKnowledge(_context),
        tools = AgentTools(_context),
        workflow = AgentWorkflow(_context),
        clientTools = AgentClientTools(_context),
        greetingPresets = AgentGreetingPresets(_context),
        variables = AgentVariables(_context),
        widget = AgentWidget(_context);

  final ClientContext _context;

  /// Sessions with your agents.
  final AgentSessions sessions;

  /// The agent's conversations on every channel: list, read, transcript and
  /// recording.
  final AgentConversations conversations;

  /// The agent's test runs.
  final AgentTestRuns testRuns;

  /// The sources the agent answers from, and how it searches them.
  final AgentKnowledge knowledge;

  /// The built-in tools and the workspace tools attached to the agent.
  final AgentTools tools;

  /// The agent's workflow: its draft, published version and history.
  final AgentWorkflow workflow;

  /// The tools the app that joins a call runs.
  final AgentClientTools clientTools;

  /// The saved opening lines, per language.
  final AgentGreetingPresets greetingPresets;

  /// Where the agent's variables are used, and renaming them.
  final AgentVariables variables;

  /// The agent's website widget settings.
  final AgentWidget widget;

  /// Lists agents, last changed first: one page of at most [limit]. Without
  /// [status] (`active` or `archived`) it lists every agent that isn't
  /// archived; [q] matches part of the name. Needs `agents:read`.
  Future<Page<AgentSummary>> list({
    int? offset,
    int? limit,
    String? status,
    String? q,
    RequestOptions? options,
  }) =>
      _context.call(_list(offset, limit, status, q, options),
          _page(offset, limit, status, q, options));

  /// [list], returning the HTTP response too.
  Future<RawResponse<Page<AgentSummary>>> listWithResponse({
    int? offset,
    int? limit,
    String? status,
    String? q,
    RequestOptions? options,
  }) =>
      _context.callRaw(_list(offset, limit, status, q, options),
          _page(offset, limit, status, q, options));

  /// Every agent, last changed first, fetching pages of [limit] as they are
  /// needed. An agent is never returned twice.
  Stream<AgentSummary> listAll({
    int? limit,
    String? status,
    String? q,
    RequestOptions? options,
  }) =>
      allItems(
        () => list(limit: limit, status: status, q: q, options: options),
        (agent) => agent.id,
      );

  ApiRequest _list(
    int? offset,
    int? limit,
    String? status,
    String? q,
    RequestOptions? options,
  ) =>
      _context.request(
        agentsList,
        query: {
          ...pageQuery(offset, limit),
          if (status != null) 'status': status,
          if (q != null) 'q': q,
        },
        options: options,
      );

  Page<AgentSummary> Function(ApiResponse) _page(
    int? offset,
    int? limit,
    String? status,
    String? q,
    RequestOptions? options,
  ) =>
      pageParser(
        AgentSummary.fromJson,
        'AgentSummary',
        offset: offset,
        limit: limit,
        fetch: (next) => list(
            offset: next, limit: limit, status: status, q: q, options: options),
      );

  /// Gets an agent with all its settings. Needs `agents:read`.
  Future<Agent> get(Object agentId, {RequestOptions? options}) =>
      _context.call(_agent(agentsGet, agentId, options), _parseAgent);

  /// [get], returning the HTTP response too.
  Future<RawResponse<Agent>> getWithResponse(
    Object agentId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(_agent(agentsGet, agentId, options), _parseAgent);

  /// Creates an agent. Needs `agents:write`.
  ///
  /// Every call sends an `Idempotency-Key` (yours, from
  /// [RequestOptions.idempotencyKey], or a new one), so a lost response is
  /// retried without making a second agent. While an earlier request with
  /// the same key still runs, it is sent again every 5 s, for up to
  /// [RequestOptions.waitTimeout] (20 minutes).
  Future<Agent> create(CreateAgentParams params, {RequestOptions? options}) =>
      _context.call(_create(params, options), _parseAgent);

  /// [create], returning the HTTP response too.
  Future<RawResponse<Agent>> createWithResponse(
    CreateAgentParams params, {
    RequestOptions? options,
  }) =>
      _context.callRaw(_create(params, options), _parseAgent);

  ApiRequest _create(CreateAgentParams params, RequestOptions? options) =>
      _context.request(agentsCreate, json: params.toJson(), options: options);

  /// Changes an agent: only the fields set in [params] are sent, the rest
  /// keep their value. Needs `agents:write`; linking databases (`dbTools`)
  /// also needs Manage tools for the key's creator. A lost response is not
  /// retried, because the change may have been made.
  Future<Agent> update(
    Object agentId,
    UpdateAgentParams params, {
    RequestOptions? options,
  }) =>
      _context.call(
        _agent(agentsUpdate, agentId, options, json: params.toJson()),
        _parseAgent,
      );

  /// [update], returning the HTTP response too.
  Future<RawResponse<Agent>> updateWithResponse(
    Object agentId,
    UpdateAgentParams params, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _agent(agentsUpdate, agentId, options, json: params.toJson()),
        _parseAgent,
      );

  /// Compares 2 to 4 agents side by side, with their numbers for the last
  /// 30 days. [ids] are agent IDs or agent objects, sent as one
  /// comma-separated `ids`. Needs `agents:read`.
  Future<AgentComparison> compare(
    List<Object> ids, {
    RequestOptions? options,
  }) =>
      _context.call(_compare(ids, options), _parseComparison);

  /// [compare], returning the HTTP response too.
  Future<RawResponse<AgentComparison>> compareWithResponse(
    List<Object> ids, {
    RequestOptions? options,
  }) =>
      _context.callRaw(_compare(ids, options), _parseComparison);

  ApiRequest _compare(List<Object> ids, RequestOptions? options) =>
      _context.request(
        agentsCompare,
        query: {'ids': ids.map(agentIdOf).join(',')},
        options: options,
      );

  /// Copies an agent; without [name] the copy is the original's name with
  /// (copy) added. Needs `agents:write`. Every call sends an
  /// `Idempotency-Key`, so a lost response is retried without making a
  /// second copy; the key and the wait work as in [create].
  Future<Agent> duplicate(
    Object agentId, {
    String? name,
    RequestOptions? options,
  }) =>
      _context.call(_duplicate(agentId, name, options), _parseAgent);

  /// [duplicate], returning the HTTP response too.
  Future<RawResponse<Agent>> duplicateWithResponse(
    Object agentId, {
    String? name,
    RequestOptions? options,
  }) =>
      _context.callRaw(_duplicate(agentId, name, options), _parseAgent);

  // The body is required: {} names the copy after the original.
  ApiRequest _duplicate(
          Object agentId, String? name, RequestOptions? options) =>
      _agent(agentsDuplicate, agentId, options,
          json: {if (name != null) 'name': name});

  /// Archives an agent: it answers on no channel until restored, and
  /// nothing is deleted. Needs `agents:write`.
  Future<Agent> archive(Object agentId, {RequestOptions? options}) =>
      _context.call(_agent(agentsArchive, agentId, options), _parseAgent);

  /// [archive], returning the HTTP response too.
  Future<RawResponse<Agent>> archiveWithResponse(
    Object agentId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(_agent(agentsArchive, agentId, options), _parseAgent);

  /// Restores an archived agent. Needs `agents:write`.
  Future<Agent> restore(Object agentId, {RequestOptions? options}) =>
      _context.call(_agent(agentsRestore, agentId, options), _parseAgent);

  /// [restore], returning the HTTP response too.
  Future<RawResponse<Agent>> restoreWithResponse(
    Object agentId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(_agent(agentsRestore, agentId, options), _parseAgent);

  ApiRequest _agent(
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

/// Agent sessions: `client.agents.sessions`.
///
/// Start a session on your server, then hand the room token to the one
/// client that joins.
final class AgentSessions {
  AgentSessions._(this._context);

  final ClientContext _context;

  /// Starts a session with agent [agentId] (an ID, or an agent object).
  /// Everything you leave out keeps the agent's own setting.
  ///
  /// * [channel]: a voice room ([AgentChannel.voice], the API's default) or
  ///   a text chat ([AgentChannel.chat]).
  /// * [language]: such as `ar`; one of the agent's voices must speak it.
  /// * [variables]: strings, numbers and booleans for the agent's
  ///   `{{ variables }}`, up to 50 and 2 KB. A name that starts with
  ///   `secret__` reaches tool headers only, never the model.
  /// * [firstMessage]: how the agent opens.
  /// * [idleTimeoutSeconds] (30 to 600): silence before the agent ends the
  ///   call. [maxPauseSeconds] (0 to 600): the longest pause; 0 turns
  ///   pausing off. Voice only.
  /// * [clientTools]: tools the joining app runs, on top of the agent's
  ///   saved ones.
  /// * [callType]: [AgentCallType.avatar] for a video call, when the agent
  ///   and the plan have it.
  /// * [draftWorkflow]: run the agent's unpublished workflow, to test it.
  ///
  /// The result carries the room token, which the API sends only this once:
  /// keep it secret. Every call sends an `Idempotency-Key` (yours, from
  /// [RequestOptions.idempotencyKey], or a new one), so it is retried
  /// safely: the API answers a repeat within 10 minutes with the same
  /// session and token. A busy agent throws [ConcurrencyLimitException] and
  /// isn't retried: try again after its `retryAfter`.
  Future<StartedAgentSession> start(
    Object agentId, {
    AgentChannel? channel,
    String? language,
    Map<String, Object>? variables,
    FirstMessage? firstMessage,
    int? idleTimeoutSeconds,
    int? maxPauseSeconds,
    List<ClientToolSpec>? clientTools,
    AgentCallType? callType,
    bool? draftWorkflow,
    RequestOptions? options,
  }) =>
      _context.call(
        _start(
          agentId,
          compact({
            'channel': channel?.value,
            'language': language,
            'variables': variables,
            'first_message': firstMessage?.toJson(),
            'idle_timeout_seconds': idleTimeoutSeconds,
            'max_pause_seconds': maxPauseSeconds,
            'client_tools': clientTools?.map((t) => t.toJson()).toList(),
            'call_type': callType?.value,
            'draft_workflow': draftWorkflow,
          }),
          options,
        ),
        _parseStarted,
      );

  /// [start], returning the HTTP response too.
  Future<RawResponse<StartedAgentSession>> startWithResponse(
    Object agentId, {
    AgentChannel? channel,
    String? language,
    Map<String, Object>? variables,
    FirstMessage? firstMessage,
    int? idleTimeoutSeconds,
    int? maxPauseSeconds,
    List<ClientToolSpec>? clientTools,
    AgentCallType? callType,
    bool? draftWorkflow,
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _start(
          agentId,
          compact({
            'channel': channel?.value,
            'language': language,
            'variables': variables,
            'first_message': firstMessage?.toJson(),
            'idle_timeout_seconds': idleTimeoutSeconds,
            'max_pause_seconds': maxPauseSeconds,
            'client_tools': clientTools?.map((t) => t.toJson()).toList(),
            'call_type': callType?.value,
            'draft_workflow': draftWorkflow,
          }),
          options,
        ),
        _parseStarted,
      );

  ApiRequest _start(
    Object agentId,
    Map<String, Object> json,
    RequestOptions? options,
  ) =>
      _context.request(
        agentSessionsStart,
        path: {'agentId': agentIdOf(agentId)},
        json: json,
        options: options,
      );

  /// Lists the agent's open sessions, newest first: end the ones you no
  /// longer use. Only sessions started through the API or the portal; phone
  /// calls and website widgets aren't listed.
  Future<List<ActiveAgentSession>> list(
    Object agentId, {
    RequestOptions? options,
  }) =>
      _context.call(_list(agentId, options), _parseActive);

  /// [list], returning the HTTP response too.
  Future<RawResponse<List<ActiveAgentSession>>> listWithResponse(
    Object agentId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(_list(agentId, options), _parseActive);

  ApiRequest _list(Object agentId, RequestOptions? options) => _context.request(
        agentSessionsList,
        path: {'agentId': agentIdOf(agentId)},
        query: const {'status': 'active'},
        options: options,
      );

  /// Gets a session: its status, what it started with and why it ended.
  Future<AgentSessionDetail> get(
    Object agentId,
    String sessionId, {
    RequestOptions? options,
  }) =>
      _context.call(
        _session(agentSessionsGet, agentId, sessionId, options),
        _parseDetail,
      );

  /// [get], returning the HTTP response too.
  Future<RawResponse<AgentSessionDetail>> getWithResponse(
    Object agentId,
    String sessionId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _session(agentSessionsGet, agentId, sessionId, options),
        _parseDetail,
      );

  /// Ends a session.
  Future<AgentSessionDetail> end(
    Object agentId,
    String sessionId, {
    RequestOptions? options,
  }) =>
      _context.call(
        _session(agentSessionsEnd, agentId, sessionId, options),
        _parseDetail,
      );

  /// [end], returning the HTTP response too.
  Future<RawResponse<AgentSessionDetail>> endWithResponse(
    Object agentId,
    String sessionId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _session(agentSessionsEnd, agentId, sessionId, options),
        _parseDetail,
      );

  ApiRequest _session(
    Operation operation,
    Object agentId,
    String sessionId,
    RequestOptions? options,
  ) =>
      _context.request(
        operation,
        path: {'agentId': agentIdOf(agentId), 'sessionId': sessionId},
        options: options,
      );
}
