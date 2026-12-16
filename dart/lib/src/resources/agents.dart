/// Agents: widget tickets and agent sessions, called from your server.
library;

import 'package:meta/meta.dart';

import '../errors.dart';
import '../models/agents.dart';
import '../models/base.dart' show jsonObject;
import '../models/enums.dart';
import '../operations.dart';
import '../params.dart';
import '../response.dart';
import '../transport/http_transport.dart' show ApiRequest, ApiResponse;
import 'context.dart';

final _parseTicket = modelParser(WidgetTicket.fromJson, 'WidgetTicket');
final _parseStarted =
    modelParser(StartedAgentSession.fromJson, 'StartedAgentSession');
final _parseDetail = modelParser(AgentSessionDetail.fromJson, 'AgentSession');

List<ActiveAgentSession> _parseActive(ApiResponse response) {
  final data = response.data;
  if (data is! List) {
    throw const FormatException('expected a list of sessions');
  }
  return [
    for (final item in data)
      ActiveAgentSession.fromJson(
        jsonObject(item, 'ActiveAgentSession'),
        requestId: response.requestId,
      ),
  ];
}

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
final class Agents {
  /// Internal: the client creates it.
  @internal
  Agents(ClientContext context) : sessions = AgentSessions._(context);

  /// Sessions with your agents.
  final AgentSessions sessions;
}

/// Agent sessions: `client.agents.sessions`.
///
/// Start a session on your server, then hand the room token to the one
/// client that joins.
final class AgentSessions {
  AgentSessions._(this._context);

  final ClientContext _context;

  /// Starts a session with agent [agentId]. Everything you leave out keeps
  /// the agent's own setting.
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
    String agentId, {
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
    String agentId, {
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
    String agentId,
    Map<String, Object> json,
    RequestOptions? options,
  ) =>
      _context.request(
        agentSessionsStart,
        path: {'agentId': agentId},
        json: json,
        options: options,
      );

  /// Lists the agent's open sessions, newest first: end the ones you no
  /// longer use. Only sessions started through the API or the portal; phone
  /// calls and website widgets aren't listed.
  Future<List<ActiveAgentSession>> list(
    String agentId, {
    RequestOptions? options,
  }) =>
      _context.call(_list(agentId, options), _parseActive);

  /// [list], returning the HTTP response too.
  Future<RawResponse<List<ActiveAgentSession>>> listWithResponse(
    String agentId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(_list(agentId, options), _parseActive);

  ApiRequest _list(String agentId, RequestOptions? options) => _context.request(
        agentSessionsList,
        path: {'agentId': agentId},
        query: const {'status': 'active'},
        options: options,
      );

  /// Gets a session: its status, what it started with and why it ended.
  Future<AgentSessionDetail> get(
    String agentId,
    String sessionId, {
    RequestOptions? options,
  }) =>
      _context.call(
        _session(agentSessionsGet, agentId, sessionId, options),
        _parseDetail,
      );

  /// [get], returning the HTTP response too.
  Future<RawResponse<AgentSessionDetail>> getWithResponse(
    String agentId,
    String sessionId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _session(agentSessionsGet, agentId, sessionId, options),
        _parseDetail,
      );

  /// Ends a session.
  Future<AgentSessionDetail> end(
    String agentId,
    String sessionId, {
    RequestOptions? options,
  }) =>
      _context.call(
        _session(agentSessionsEnd, agentId, sessionId, options),
        _parseDetail,
      );

  /// [end], returning the HTTP response too.
  Future<RawResponse<AgentSessionDetail>> endWithResponse(
    String agentId,
    String sessionId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _session(agentSessionsEnd, agentId, sessionId, options),
        _parseDetail,
      );

  ApiRequest _session(
    Operation operation,
    String agentId,
    String sessionId,
    RequestOptions? options,
  ) =>
      _context.request(
        operation,
        path: {'agentId': agentId, 'sessionId': sessionId},
        options: options,
      );
}
