/// Workspace tools (webhook and OpenAPI), and the vault's secrets and auth
/// connections they refer to by ID. Every call needs the `tools:write`
/// scope on the key, reads included.
library;

import 'package:meta/meta.dart';

import '../models/agent_management.dart';
import '../operations.dart';
import '../pagination.dart';
import '../params.dart';
import '../response.dart';
import '../transport/http_transport.dart' show ApiRequest, ApiResponse;
import 'context.dart';

final _parseTool = modelParser(Tool.fromJson, 'Tool');
final _parsePreview = modelParser(OpenApiPreview.fromJson, 'OpenApiPreview');

/// One offset-paged list: its request, and the page that fetches the next.
final class _PagedList<T> {
  const _PagedList(this._context, this._operation, this._fromJson, this._name);

  final ClientContext _context;
  final Operation _operation;
  final FromJson<T> _fromJson;
  final String _name;

  Future<Page<T>> list(int? offset, int? limit, RequestOptions? options) =>
      _context.call(
          _request(offset, limit, options), _page(offset, limit, options));

  Future<RawResponse<Page<T>>> listWithResponse(
    int? offset,
    int? limit,
    RequestOptions? options,
  ) =>
      _context.callRaw(
          _request(offset, limit, options), _page(offset, limit, options));

  ApiRequest _request(int? offset, int? limit, RequestOptions? options) =>
      _context.request(_operation,
          query: pageQuery(offset, limit), options: options);

  Page<T> Function(ApiResponse) _page(
    int? offset,
    int? limit,
    RequestOptions? options,
  ) =>
      pageParser(
        _fromJson,
        _name,
        offset: offset,
        limit: limit,
        fetch: (next) => list(next, limit, options),
      );
}

/// Workspace tools: `client.tools`. Every call needs `tools:write`.
final class Tools {
  /// Internal: the client creates it.
  @internal
  Tools(this._context)
      : _pages = _PagedList(_context, toolsList, Tool.fromJson, 'Tool');

  final ClientContext _context;
  final _PagedList<Tool> _pages;

  /// The workspace's tools: one page of at most [limit]. Needs
  /// `tools:write`. Tools show their URLs and the secret and connection IDs
  /// they use, never secret values.
  Future<Page<Tool>> list({int? offset, int? limit, RequestOptions? options}) =>
      _pages.list(offset, limit, options);

  /// [list], returning the HTTP response too.
  Future<RawResponse<Page<Tool>>> listWithResponse({
    int? offset,
    int? limit,
    RequestOptions? options,
  }) =>
      _pages.listWithResponse(offset, limit, options);

  /// Every workspace tool, fetching pages of [limit] as they are needed. A
  /// tool is never returned twice.
  Stream<Tool> listAll({int? limit, RequestOptions? options}) =>
      allItems(() => list(limit: limit, options: options), (tool) => tool.id);

  /// Gets one workspace tool. Needs `tools:write`.
  Future<Tool> get(String toolId, {RequestOptions? options}) =>
      _context.call(_get(toolId, options), _parseTool);

  /// [get], returning the HTTP response too.
  Future<RawResponse<Tool>> getWithResponse(
    String toolId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(_get(toolId, options), _parseTool);

  ApiRequest _get(String toolId, RequestOptions? options) =>
      _context.request(toolsGet, path: {'toolId': toolId}, options: options);

  /// Creates a tool that calls one public https URL with the parameters you
  /// describe. Needs `tools:write`.
  ///
  /// [name] must be unique in the workspace. Secret header values and auth
  /// connections are referenced by ID, from `secrets.list` and
  /// `authConnections.list`; plain values that look like credentials are
  /// refused. The API can't delete tools.
  ///
  /// Every call sends an `Idempotency-Key` (yours, from
  /// [RequestOptions.idempotencyKey], or a new one), so a lost response is
  /// retried without making a second tool. [RequestOptions.waitTimeout]
  /// works as in `agents.create`.
  Future<Tool> createWebhook({
    required String name,
    required WebhookInput webhook,
    String? description,
    RequestOptions? options,
  }) =>
      _context.call(
          _createWebhook(name, webhook, description, options), _parseTool);

  /// [createWebhook], returning the HTTP response too.
  Future<RawResponse<Tool>> createWebhookWithResponse({
    required String name,
    required WebhookInput webhook,
    String? description,
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _createWebhook(name, webhook, description, options), _parseTool);

  ApiRequest _createWebhook(
    String name,
    WebhookInput webhook,
    String? description,
    RequestOptions? options,
  ) =>
      _context.request(
        toolsCreateWebhook,
        json: compact(
            {'name': name, 'description': description, 'webhook': webhook}),
        options: options,
      );

  /// Imports an OpenAPI document as one tool, with an operation for each
  /// endpoint. Needs `tools:write`.
  ///
  /// Send exactly one of [spec] (the document as a map, sent as given) or
  /// [url] (a public https URL). [baseUrlOverride] is the server the tool
  /// calls. [includeOperations] picks operations by name (all when left
  /// out); [operationEdits] changes one operation's description, fixed
  /// values or auth. Check the import first with [previewOpenApi].
  ///
  /// Every call sends an `Idempotency-Key`, so a lost response is retried
  /// without making a second tool. The key and the wait work as in
  /// [createWebhook].
  Future<Tool> createOpenApi({
    required String name,
    required String baseUrlOverride,
    Map<String, Object?>? spec,
    String? url,
    String? description,
    List<String>? includeOperations,
    String? authConnectionId,
    List<OperationEditInput>? operationEdits,
    RequestOptions? options,
  }) =>
      _context.call(
        _createOpenApi(name, baseUrlOverride, spec, url, description,
            includeOperations, authConnectionId, operationEdits, options),
        _parseTool,
      );

  /// [createOpenApi], returning the HTTP response too.
  Future<RawResponse<Tool>> createOpenApiWithResponse({
    required String name,
    required String baseUrlOverride,
    Map<String, Object?>? spec,
    String? url,
    String? description,
    List<String>? includeOperations,
    String? authConnectionId,
    List<OperationEditInput>? operationEdits,
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _createOpenApi(name, baseUrlOverride, spec, url, description,
            includeOperations, authConnectionId, operationEdits, options),
        _parseTool,
      );

  ApiRequest _createOpenApi(
    String name,
    String baseUrlOverride,
    Map<String, Object?>? spec,
    String? url,
    String? description,
    List<String>? includeOperations,
    String? authConnectionId,
    List<OperationEditInput>? operationEdits,
    RequestOptions? options,
  ) =>
      _context.request(
        toolsCreateOpenApi,
        json: compact({
          'name': name,
          'baseUrlOverride': baseUrlOverride,
          'spec': spec,
          'url': url,
          'description': description,
          'includeOperations': includeOperations,
          'authConnectionId': authConnectionId,
          'operationEdits': operationEdits,
        }),
        options: options,
      );

  /// Lists the operations [createOpenApi] would import from a document.
  /// Nothing is saved. Needs `tools:write`.
  ///
  /// Send exactly one of [spec] (the document as a map, sent as given) or
  /// [url].
  Future<OpenApiPreview> previewOpenApi({
    Map<String, Object?>? spec,
    String? url,
    String? baseUrlOverride,
    RequestOptions? options,
  }) =>
      _context.call(
          _preview(spec, url, baseUrlOverride, options), _parsePreview);

  /// [previewOpenApi], returning the HTTP response too.
  Future<RawResponse<OpenApiPreview>> previewOpenApiWithResponse({
    Map<String, Object?>? spec,
    String? url,
    String? baseUrlOverride,
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _preview(spec, url, baseUrlOverride, options), _parsePreview);

  ApiRequest _preview(
    Map<String, Object?>? spec,
    String? url,
    String? baseUrlOverride,
    RequestOptions? options,
  ) =>
      _context.request(
        toolsPreviewOpenApi,
        json: compact(
            {'spec': spec, 'url': url, 'baseUrlOverride': baseUrlOverride}),
        options: options,
      );
}

/// The workspace vault's secrets: `client.secrets`. Needs `tools:write`.
final class Secrets {
  /// Internal: the client creates it.
  @internal
  Secrets(ClientContext context)
      : _pages = _PagedList(context, secretsList, Secret.fromJson, 'Secret');

  final _PagedList<Secret> _pages;

  /// The secrets in the workspace vault: ID, name and creation time, one
  /// page of at most [limit]. Needs `tools:write`.
  ///
  /// Values are never returned; they can only be entered in the portal. Use
  /// an ID as a tool's `secretId`.
  Future<Page<Secret>> list({
    int? offset,
    int? limit,
    RequestOptions? options,
  }) =>
      _pages.list(offset, limit, options);

  /// [list], returning the HTTP response too.
  Future<RawResponse<Page<Secret>>> listWithResponse({
    int? offset,
    int? limit,
    RequestOptions? options,
  }) =>
      _pages.listWithResponse(offset, limit, options);

  /// Every secret, fetching pages of [limit] as they are needed. A secret
  /// is never returned twice.
  Stream<Secret> listAll({int? limit, RequestOptions? options}) => allItems(
      () => list(limit: limit, options: options), (secret) => secret.id);
}

/// The workspace vault's auth connections: `client.authConnections`. Needs
/// `tools:write`.
final class AuthConnections {
  /// Internal: the client creates it.
  @internal
  AuthConnections(ClientContext context)
      : _pages = _PagedList(context, authConnectionsList,
            AuthConnection.fromJson, 'AuthConnection');

  final _PagedList<AuthConnection> _pages;

  /// The auth connections in the workspace vault: ID, name, type and
  /// creation time, one page of at most [limit]. Needs `tools:write`.
  ///
  /// Credentials are never returned; they can only be entered in the
  /// portal. Use an ID as a tool's `connectionId` or `authConnectionId`.
  Future<Page<AuthConnection>> list({
    int? offset,
    int? limit,
    RequestOptions? options,
  }) =>
      _pages.list(offset, limit, options);

  /// [list], returning the HTTP response too.
  Future<RawResponse<Page<AuthConnection>>> listWithResponse({
    int? offset,
    int? limit,
    RequestOptions? options,
  }) =>
      _pages.listWithResponse(offset, limit, options);

  /// Every auth connection, fetching pages of [limit] as they are needed. A
  /// connection is never returned twice.
  Stream<AuthConnection> listAll({int? limit, RequestOptions? options}) =>
      allItems(() => list(limit: limit, options: options),
          (connection) => connection.id);
}
