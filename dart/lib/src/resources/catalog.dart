/// What an agent can be built from: the voices it can speak with and the
/// language models it can think with. Every call needs the `agents:read`
/// scope.
library;

import 'package:meta/meta.dart';

import '../models/agent_management.dart';
import '../operations.dart';
import '../pagination.dart';
import '../response.dart';
import '../transport/http_transport.dart' show ApiRequest, ApiResponse;
import 'context.dart';

final _parseModels = listParser(LlmModel.fromJson, 'LlmModel');
final _parseEstimate = modelParser(LlmEstimate.fromJson, 'LlmEstimate');

/// The voices an agent can speak with: `client.agentVoices`.
final class AgentVoices {
  /// Internal: the client creates it.
  @internal
  AgentVoices(this._context);

  final ClientContext _context;

  /// The active EchoNova voices and this workspace's cloned voices: one page
  /// of at most [limit]. Needs `agents:read`.
  ///
  /// Pass a voice's [AgentVoice.id] as `voiceId` in an agent's `voices`.
  /// [dialect], [gender] and [q] (part of the name) narrow the list; the
  /// dialects are the ones the API knows, so read them from the voices
  /// themselves. The next pages keep the filters.
  Future<Page<AgentVoice>> list({
    int? offset,
    int? limit,
    String? dialect,
    String? gender,
    String? q,
    RequestOptions? options,
  }) =>
      _context.call(_list(offset, limit, dialect, gender, q, options),
          _page(offset, limit, dialect, gender, q, options));

  /// [list], returning the HTTP response too.
  Future<RawResponse<Page<AgentVoice>>> listWithResponse({
    int? offset,
    int? limit,
    String? dialect,
    String? gender,
    String? q,
    RequestOptions? options,
  }) =>
      _context.callRaw(_list(offset, limit, dialect, gender, q, options),
          _page(offset, limit, dialect, gender, q, options));

  /// Every voice that matches, fetching pages of [limit] as they are
  /// needed. A voice is never returned twice.
  Stream<AgentVoice> listAll({
    int? limit,
    String? dialect,
    String? gender,
    String? q,
    RequestOptions? options,
  }) =>
      allItems(
        () => list(
            limit: limit,
            dialect: dialect,
            gender: gender,
            q: q,
            options: options),
        (voice) => voice.id,
      );

  ApiRequest _list(
    int? offset,
    int? limit,
    String? dialect,
    String? gender,
    String? q,
    RequestOptions? options,
  ) =>
      _context.request(
        agentVoicesList,
        query: {
          ...pageQuery(offset, limit),
          if (dialect != null) 'dialect': dialect,
          if (gender != null) 'gender': gender,
          if (q != null) 'q': q,
        },
        options: options,
      );

  Page<AgentVoice> Function(ApiResponse) _page(
    int? offset,
    int? limit,
    String? dialect,
    String? gender,
    String? q,
    RequestOptions? options,
  ) =>
      pageParser(
        AgentVoice.fromJson,
        'AgentVoice',
        offset: offset,
        limit: limit,
        fetch: (next) => list(
            offset: next,
            limit: limit,
            dialect: dialect,
            gender: gender,
            q: q,
            options: options),
      );
}

/// The language models an agent can think with: `client.llm`.
final class Llm {
  /// Internal: the client creates it.
  @internal
  Llm(this._context);

  final ClientContext _context;

  /// The language models an agent can think with. Needs `agents:read`.
  ///
  /// Pass a model's [LlmModel.model] as `llmModel` when you create or update
  /// an agent, or to [estimate].
  Future<List<LlmModel>> models({RequestOptions? options}) => _context.call(
      _context.request(llmModels, options: options), _parseModels);

  /// [models], returning the HTTP response too.
  Future<RawResponse<List<LlmModel>>> modelsWithResponse(
          {RequestOptions? options}) =>
      _context.callRaw(
          _context.request(llmModels, options: options), _parseModels);

  /// What one model costs this workspace in credits: per minute of a voice
  /// call and per million tokens.
  ///
  /// Prices are `null` when the workspace has no usable rate card. Needs
  /// `agents:read`.
  Future<LlmEstimate> estimate({
    required String model,
    RequestOptions? options,
  }) =>
      _context.call(_estimate(model, options), _parseEstimate);

  /// [estimate], returning the HTTP response too.
  Future<RawResponse<LlmEstimate>> estimateWithResponse({
    required String model,
    RequestOptions? options,
  }) =>
      _context.callRaw(_estimate(model, options), _parseEstimate);

  ApiRequest _estimate(String model, RequestOptions? options) =>
      _context.request(llmEstimate, query: {'model': model}, options: options);
}
