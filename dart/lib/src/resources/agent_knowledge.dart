/// An agent's knowledge: the sources it answers from, and how it searches
/// them. Reads need the `agents:read` scope, changes `agents:write`.
library;

import 'package:meta/meta.dart';

import '../models/agent_management.dart';
import '../operations.dart';
import '../response.dart';
import '../transport/http_transport.dart' show ApiRequest;
import 'context.dart';

final _parseItem = modelParser(KnowledgeItem.fromJson, 'KnowledgeItem');
final _parseItems = listParser(KnowledgeItem.fromJson, 'KnowledgeItem');
final _parseRag = modelParser(RagSettings.fromJson, 'RagSettings');

/// An agent's knowledge: `client.agents.knowledge`.
///
/// Every method takes an agent ID or an agent object as `agentId`.
final class AgentKnowledge {
  /// Internal: the client creates it.
  @internal
  AgentKnowledge(this._context);

  final ClientContext _context;

  /// The folders and sources the agent answers from, with each source's
  /// indexing status. Needs `agents:read`.
  Future<List<KnowledgeItem>> list(Object agentId, {RequestOptions? options}) =>
      _context.call(
          _request(agentKnowledgeList, agentId, options), _parseItems);

  /// [list], returning the HTTP response too.
  Future<RawResponse<List<KnowledgeItem>>> listWithResponse(
    Object agentId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _request(agentKnowledgeList, agentId, options), _parseItems);

  /// Adds a text source to the workspace knowledge and to this agent. Needs
  /// `agents:write`.
  ///
  /// It is indexed in the background: [list] shows its status. Indexing
  /// uses workspace credits, and an API key's credit limit doesn't cap it.
  Future<KnowledgeItem> addText(
    Object agentId, {
    required String name,
    required String content,
    RequestOptions? options,
  }) =>
      _context.call(_addText(agentId, name, content, options), _parseItem);

  /// [addText], returning the HTTP response too.
  Future<RawResponse<KnowledgeItem>> addTextWithResponse(
    Object agentId, {
    required String name,
    required String content,
    RequestOptions? options,
  }) =>
      _context.callRaw(_addText(agentId, name, content, options), _parseItem);

  ApiRequest _addText(
    Object agentId,
    String name,
    String content,
    RequestOptions? options,
  ) =>
      _request(agentKnowledgeAddText, agentId, options,
          json: {'name': name, 'content': content});

  /// Adds a public https page, or a site crawled from it, to the workspace
  /// knowledge and to this agent. Needs `agents:write`.
  ///
  /// [type]: `single_url` (the API's default) reads one page; `website`
  /// follows links from it, [depth] links deep and up to [maxUrls] pages.
  /// Without [name] the source is named after the URL. It is read in the
  /// background and never re-crawled: [list] shows its status. Indexing uses
  /// workspace credits, and an API key's credit limit doesn't cap it.
  Future<KnowledgeItem> addWeb(
    Object agentId, {
    required String url,
    String? name,
    String? type,
    int? depth,
    int? maxUrls,
    RequestOptions? options,
  }) =>
      _context.call(
        _addWeb(agentId, url, name, type, depth, maxUrls, options),
        _parseItem,
      );

  /// [addWeb], returning the HTTP response too.
  Future<RawResponse<KnowledgeItem>> addWebWithResponse(
    Object agentId, {
    required String url,
    String? name,
    String? type,
    int? depth,
    int? maxUrls,
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _addWeb(agentId, url, name, type, depth, maxUrls, options),
        _parseItem,
      );

  ApiRequest _addWeb(
    Object agentId,
    String url,
    String? name,
    String? type,
    int? depth,
    int? maxUrls,
    RequestOptions? options,
  ) =>
      _request(
        agentKnowledgeAddWeb,
        agentId,
        options,
        json: compact({
          'url': url,
          'name': name,
          'type': type,
          'depth': depth,
          'maxUrls': maxUrls,
        }),
      );

  /// Turns answering from knowledge on or off, and sets how it searches.
  /// Needs `agents:write`.
  ///
  /// [topK] is how many passages it reads for each answer; [minSimilarity]
  /// (0 to 1) how close a passage must be to the question. Left out, they
  /// keep their value. A lost response is not retried, because the change
  /// may have been made.
  Future<RagSettings> setRag(
    Object agentId, {
    required bool enabled,
    int? topK,
    double? minSimilarity,
    RequestOptions? options,
  }) =>
      _context.call(
        _setRag(agentId, enabled, topK, minSimilarity, options),
        _parseRag,
      );

  /// [setRag], returning the HTTP response too.
  Future<RawResponse<RagSettings>> setRagWithResponse(
    Object agentId, {
    required bool enabled,
    int? topK,
    double? minSimilarity,
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _setRag(agentId, enabled, topK, minSimilarity, options),
        _parseRag,
      );

  ApiRequest _setRag(
    Object agentId,
    bool enabled,
    int? topK,
    double? minSimilarity,
    RequestOptions? options,
  ) =>
      _request(
        agentKnowledgeSetRag,
        agentId,
        options,
        json: compact({
          'enabled': enabled,
          'topK': topK,
          'minSimilarity': minSimilarity,
        }),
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
