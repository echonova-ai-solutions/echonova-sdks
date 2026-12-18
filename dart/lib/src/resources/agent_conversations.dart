/// Agent conversations (the history of sessions on every channel) and test
/// runs. Both are read-only and need the `agents:read` scope.
library;

import 'package:meta/meta.dart';

import '../errors.dart';
import '../models/agent_management.dart';
import '../operations.dart';
import '../pagination.dart';
import '../response.dart';
import '../transport/http_transport.dart' show ApiRequest, ApiResponse;
import 'context.dart';

final _parseDetail =
    modelParser(ConversationDetail.fromJson, 'ConversationDetail');
final _parseRecording = modelParser(RecordingLink.fromJson, 'RecordingLink');
final _parseTestRun = modelParser(TestRunDetail.fromJson, 'TestRunDetail');

final _parseMessages = listParser(Message.fromJson, 'Message');
final _parseTestRuns = listParser(TestRun.fromJson, 'TestRun');

/// [before] as the API reads it: text as given, a [DateTime] in UTC.
String? _beforeText(Object? before) => switch (before) {
      null => null,
      final String text => text,
      final DateTime time => time.toUtc().toIso8601String(),
      _ =>
        throw UsageException('before must be an ISO 8601 String or a DateTime'),
    };

/// An agent's conversations on every channel:
/// `client.agents.conversations`.
///
/// Every method takes an agent ID or an agent object as `agentId`, and
/// needs `agents:read`.
final class AgentConversations {
  /// Internal: the client creates it.
  @internal
  AgentConversations(this._context);

  final ClientContext _context;

  /// The agent's conversations on every channel, newest first: one page of
  /// at most [limit]. Needs `agents:read`.
  Future<Page<Conversation>> list(
    Object agentId, {
    int? offset,
    int? limit,
    RequestOptions? options,
  }) =>
      _context.call(_list(agentId, offset, limit, options),
          _page(agentId, offset, limit, options));

  /// [list], returning the HTTP response too.
  Future<RawResponse<Page<Conversation>>> listWithResponse(
    Object agentId, {
    int? offset,
    int? limit,
    RequestOptions? options,
  }) =>
      _context.callRaw(_list(agentId, offset, limit, options),
          _page(agentId, offset, limit, options));

  /// Every conversation of the agent, newest first, fetching pages of
  /// [limit] as they are needed. A conversation is never returned twice.
  Stream<Conversation> listAll(
    Object agentId, {
    int? limit,
    RequestOptions? options,
  }) =>
      allItems(
        () => list(agentId, limit: limit, options: options),
        (conversation) => conversation.id,
      );

  ApiRequest _list(
    Object agentId,
    int? offset,
    int? limit,
    RequestOptions? options,
  ) =>
      _context.request(
        agentConversationsList,
        path: {'agentId': agentIdOf(agentId)},
        query: pageQuery(offset, limit),
        options: options,
      );

  Page<Conversation> Function(ApiResponse) _page(
    Object agentId,
    int? offset,
    int? limit,
    RequestOptions? options,
  ) =>
      pageParser(
        Conversation.fromJson,
        'Conversation',
        offset: offset,
        limit: limit,
        fetch: (next) =>
            list(agentId, offset: next, limit: limit, options: options),
      );

  /// A conversation with its numbers, variables, tags and workflow path.
  /// Needs `agents:read`.
  ///
  /// [sessionId] is the ID of the session that made it.
  Future<ConversationDetail> get(
    Object agentId,
    String sessionId, {
    RequestOptions? options,
  }) =>
      _context.call(
        _conversation(agentConversationsGet, agentId, sessionId, options),
        _parseDetail,
      );

  /// [get], returning the HTTP response too.
  Future<RawResponse<ConversationDetail>> getWithResponse(
    Object agentId,
    String sessionId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _conversation(agentConversationsGet, agentId, sessionId, options),
        _parseDetail,
      );

  /// The conversation's newest [limit] messages, oldest first within the
  /// list. Needs `agents:read`.
  ///
  /// [before] is an ISO 8601 date-time, as a [String] or a [DateTime]: only
  /// messages sent before it come back. To read the page before the one you
  /// have, pass the [Message.createdAt] of its oldest message. A [String]
  /// goes to the API as given; a [DateTime], local or UTC, goes as its UTC
  /// ISO 8601 text. Anything else throws [UsageException].
  Future<List<Message>> transcript(
    Object agentId,
    String sessionId, {
    int? limit,
    Object? before,
    RequestOptions? options,
  }) =>
      _context.call(
        _transcript(agentId, sessionId, limit, before, options),
        _parseMessages,
      );

  /// [transcript], returning the HTTP response too.
  Future<RawResponse<List<Message>>> transcriptWithResponse(
    Object agentId,
    String sessionId, {
    int? limit,
    Object? before,
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _transcript(agentId, sessionId, limit, before, options),
        _parseMessages,
      );

  ApiRequest _transcript(
    Object agentId,
    String sessionId,
    int? limit,
    Object? before,
    RequestOptions? options,
  ) {
    final beforeText = _beforeText(before);
    return _conversation(
      agentConversationsTranscript,
      agentId,
      sessionId,
      options,
      query: {
        if (limit != null) 'limit': '$limit',
        if (beforeText != null) 'before': beforeText,
      },
    );
  }

  /// A signed link to the call recording, valid 15 minutes. Needs
  /// `agents:read`.
  ///
  /// The link is a credential: [RecordingLink.toString] leaves it out. Ask
  /// again when it expires.
  Future<RecordingLink> recording(
    Object agentId,
    String sessionId, {
    RequestOptions? options,
  }) =>
      _context.call(
        _conversation(agentConversationsRecording, agentId, sessionId, options),
        _parseRecording,
      );

  /// [recording], returning the HTTP response too.
  Future<RawResponse<RecordingLink>> recordingWithResponse(
    Object agentId,
    String sessionId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _conversation(agentConversationsRecording, agentId, sessionId, options),
        _parseRecording,
      );

  ApiRequest _conversation(
    Operation operation,
    Object agentId,
    String sessionId,
    RequestOptions? options, {
    Map<String, String> query = const {},
  }) =>
      _context.request(
        operation,
        path: {'agentId': agentIdOf(agentId), 'sessionId': sessionId},
        query: query,
        options: options,
      );
}

/// An agent's test runs: `client.agents.testRuns`.
///
/// Every method takes an agent ID or an agent object as `agentId`, and
/// needs `agents:read`.
final class AgentTestRuns {
  /// Internal: the client creates it.
  @internal
  AgentTestRuns(this._context);

  final ClientContext _context;

  /// The agent's latest [limit] test runs, newest first, as a list (no
  /// paging). Needs `agents:read`.
  Future<List<TestRun>> list(
    Object agentId, {
    int? limit,
    RequestOptions? options,
  }) =>
      _context.call(_list(agentId, limit, options), _parseTestRuns);

  /// [list], returning the HTTP response too.
  Future<RawResponse<List<TestRun>>> listWithResponse(
    Object agentId, {
    int? limit,
    RequestOptions? options,
  }) =>
      _context.callRaw(_list(agentId, limit, options), _parseTestRuns);

  ApiRequest _list(Object agentId, int? limit, RequestOptions? options) =>
      _context.request(
        agentTestRunsList,
        path: {'agentId': agentIdOf(agentId)},
        query: {if (limit != null) 'limit': '$limit'},
        options: options,
      );

  /// A test run with its messages, oldest first. Needs `agents:read`.
  Future<TestRunDetail> get(
    Object agentId,
    String testRunId, {
    RequestOptions? options,
  }) =>
      _context.call(_get(agentId, testRunId, options), _parseTestRun);

  /// [get], returning the HTTP response too.
  Future<RawResponse<TestRunDetail>> getWithResponse(
    Object agentId,
    String testRunId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(_get(agentId, testRunId, options), _parseTestRun);

  ApiRequest _get(Object agentId, String testRunId, RequestOptions? options) =>
      _context.request(
        agentTestRunsGet,
        path: {'agentId': agentIdOf(agentId), 'testRunId': testRunId},
        options: options,
      );
}
