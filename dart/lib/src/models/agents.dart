/// Widget tickets and agent sessions.
library;

import 'base.dart';
import 'enums.dart';

/// A single-use ticket that lets one visitor open a private widget. Hand it
/// to that visitor's browser only.
final class WidgetTicket extends ApiResult {
  WidgetTicket._(
    super.raw, {
    required super.requestId,
    required this.ticket,
    required this.expiresAt,
  });

  /// Parses the API's JSON. Throws [FormatException] without `ticket`.
  factory WidgetTicket.fromJson(
    Map<String, Object?> json, {
    String? requestId,
  }) =>
      WidgetTicket._(
        json,
        requestId: requestId,
        ticket: requireString(json, 'ticket', 'WidgetTicket'),
        expiresAt: readDateTime(json['expiresAt']),
      );

  /// The ticket. It starts one session. [toString] doesn't show it.
  final String ticket;

  /// When the ticket stops working, in UTC.
  final DateTime? expiresAt;

  @override
  String toString() =>
      'WidgetTicket(expiresAt: ${expiresAt?.toIso8601String()})';
}

/// An agent session: a voice room or a text chat with one of your agents.
base class AgentSession extends ApiResult {
  AgentSession._(
    super.raw, {
    required super.requestId,
    required this.id,
    required this.agentId,
    required this.channel,
    required this.status,
    required this.startedAt,
    required this.endedAt,
  });

  /// Parses the API's JSON. Throws [FormatException] without `id` or
  /// `status`.
  factory AgentSession.fromJson(
    Map<String, Object?> json, {
    String? requestId,
  }) =>
      AgentSession._(
        json,
        requestId: requestId,
        id: requireString(json, 'id', 'AgentSession'),
        agentId: readString(json['agentId']),
        channel: _channel(json['channel']),
        status:
            AgentSessionStatus(requireString(json, 'status', 'AgentSession')),
        startedAt: readDateTime(json['startedAt']),
        endedAt: readDateTime(json['endedAt']),
      );

  /// The session ID; also the conversation ID once it ends.
  final String id;

  /// The agent's ID.
  final String? agentId;

  /// [AgentChannel.voice] or [AgentChannel.chat].
  final AgentChannel? channel;

  /// The session's state; anything but [AgentSessionStatus.active] means it
  /// is over.
  final AgentSessionStatus status;

  /// When it started, in UTC.
  final DateTime? startedAt;

  /// When it ended, or `null` while it is open.
  final DateTime? endedAt;

  @override
  String toString() => 'AgentSession(id: $id, agentId: $agentId, '
      'channel: $channel, status: $status)';
}

/// A session, what it started with and why it ended:
/// `client.agents.sessions.get` and `end`.
final class AgentSessionDetail extends AgentSession {
  AgentSessionDetail._(
    super.raw, {
    required super.requestId,
    required super.id,
    required super.agentId,
    required super.channel,
    required super.status,
    required super.startedAt,
    required super.endedAt,
    required this.language,
    required this.variables,
    required this.endReason,
  }) : super._();

  /// Parses the API's JSON. Throws [FormatException] without `id` or
  /// `status`.
  factory AgentSessionDetail.fromJson(
    Map<String, Object?> json, {
    String? requestId,
  }) =>
      AgentSessionDetail._(
        json,
        requestId: requestId,
        id: requireString(json, 'id', 'AgentSession'),
        agentId: readString(json['agentId']),
        channel: _channel(json['channel']),
        status:
            AgentSessionStatus(requireString(json, 'status', 'AgentSession')),
        startedAt: readDateTime(json['startedAt']),
        endedAt: readDateTime(json['endedAt']),
        language: readString(json['language']),
        variables: readObject(json['variables']) ?? const {},
        endReason: readString(json['endReason']),
      );

  /// The language of the voice that speaks the call, when it is known.
  final String? language;

  /// The values the session started with. Empty unless the key also has the
  /// `agents:read` scope. `secret__` values are never in them.
  final Map<String, Object?> variables;

  /// Why it ended, or `null` while it is open: `end_call`, `user_left`,
  /// `idle_timeout`, `max_duration`, `pause_timeout`, `no_join`,
  /// `out_of_credits`, `session_deleted` or `error`. Expect values added
  /// later.
  final String? endReason;
}

/// An open session: `client.agents.sessions.list`.
final class ActiveAgentSession extends ApiResult {
  ActiveAgentSession._(
    super.raw, {
    required super.requestId,
    required this.id,
    required this.status,
    required this.channel,
    required this.startedAt,
  });

  /// Parses the API's JSON. Throws [FormatException] without `id` or
  /// `status`.
  factory ActiveAgentSession.fromJson(
    Map<String, Object?> json, {
    String? requestId,
  }) =>
      ActiveAgentSession._(
        json,
        requestId: requestId,
        id: requireString(json, 'id', 'ActiveAgentSession'),
        status: AgentSessionStatus(
            requireString(json, 'status', 'ActiveAgentSession')),
        channel: _channel(json['channel']),
        startedAt: readDateTime(json['startedAt']),
      );

  /// The session ID.
  final String id;

  /// [AgentSessionStatus.active].
  final AgentSessionStatus status;

  /// [AgentChannel.voice] or [AgentChannel.chat].
  final AgentChannel? channel;

  /// When it started, in UTC.
  final DateTime? startedAt;

  @override
  String toString() => 'ActiveAgentSession(id: $id, channel: $channel)';
}

/// A session that just started, with the room [token] the joining client
/// needs.
///
/// The API sends the token once, here, and never again. Keep it secret and
/// hand it only to the client that joins. [toString] doesn't show it.
final class StartedAgentSession extends AgentSession {
  StartedAgentSession._(
    super.raw, {
    required super.requestId,
    required super.id,
    required super.agentId,
    required super.channel,
    required super.status,
    required super.startedAt,
    required super.endedAt,
    required this.token,
    required this.wsUrl,
    required this.greeting,
    required this.callType,
    required this.avatarUnavailable,
  }) : super._();

  /// Parses the API's JSON. Throws [FormatException] without `id`, `status`
  /// or `token`.
  factory StartedAgentSession.fromJson(
    Map<String, Object?> json, {
    String? requestId,
  }) =>
      StartedAgentSession._(
        json,
        requestId: requestId,
        id: requireString(json, 'id', 'StartedAgentSession'),
        agentId: readString(json['agentId']),
        channel: _channel(json['channel']),
        status: AgentSessionStatus(
          requireString(json, 'status', 'StartedAgentSession'),
        ),
        startedAt: readDateTime(json['startedAt']),
        endedAt: readDateTime(json['endedAt']),
        token: requireString(json, 'token', 'StartedAgentSession'),
        wsUrl: readString(json['wsUrl']),
        greeting: readString(json['greeting']),
        callType: switch (readString(json['callType'])) {
          final value? => AgentCallType(value),
          null => null,
        },
        avatarUnavailable: readString(json['avatarUnavailable']),
      );

  /// The room token. Secret: give it only to the client that joins.
  final String token;

  /// The room address the client connects to with [token].
  final String? wsUrl;

  /// A chat session's first agent message; `null` for voice.
  final String? greeting;

  /// The call type that started, when you asked for one.
  final AgentCallType? callType;

  /// Why an avatar call started as voice instead.
  final String? avatarUnavailable;

  @override
  String toString() => 'StartedAgentSession(id: $id, agentId: $agentId, '
      'channel: $channel, status: $status)';
}

AgentChannel? _channel(Object? value) {
  final text = readString(value);
  return text == null ? null : AgentChannel(text);
}
