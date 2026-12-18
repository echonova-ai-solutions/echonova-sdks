/// An agent's workflow: read the draft, save it, publish it, discard it or
/// remove it. Reads need the `agents:read` scope, changes `agents:write`.
library;

import 'dart:convert';

import 'package:meta/meta.dart';

import '../errors.dart';
import '../models/agent_management.dart';
import '../operations.dart';
import '../response.dart';
import '../transport/http_transport.dart' show ApiRequest;
import 'context.dart';

final _parseWorkflow = modelParser(Workflow.fromJson, 'Workflow');
final _parsePublish =
    modelParser(WorkflowPublishResult.fromJson, 'WorkflowPublishResult');
final _parseRemoved = modelParser(WorkflowRemoved.fromJson, 'WorkflowRemoved');

/// Called for every value `jsonEncode` can't write itself: refuses it, where
/// the default would call its `toJson()`.
Object? _notJson(Object? value) => throw UnsupportedError('not a JSON value');

String _describe(Object? value) => switch (value) {
      final double number => '$number',
      DateTime() => 'a DateTime (send its ISO 8601 text)',
      Map() => 'a map whose keys are not all strings',
      _ => 'a value that is not a string, number, boolean, null, list or map',
    };

/// The document as compact JSON text, keys and values as written: they are
/// the caller's data, not field names.
Map<String, Object?> _draftBody(Map<String, Object?> document, int revision) {
  final String text;
  try {
    text = const JsonEncoder(_notJson).convert(document);
  } on JsonCyclicError {
    throw UsageException(
        'document must hold only JSON values: a list or map contains itself');
  } on JsonUnsupportedObjectError catch (error) {
    throw UsageException('document must hold only JSON values: '
        '${_describe(error.unsupportedObject)}');
  } on StackOverflowError {
    // The encoder recurses: a document nested deeper than the stack overflows it.
    throw UsageException(
        'document must hold only JSON values: it is nested too deep');
  }
  return {'document': text, 'revision': revision};
}

/// An agent's workflow: `client.agents.workflow`.
///
/// Every method takes an agent ID or an agent object as `agentId`.
final class AgentWorkflow {
  /// Internal: the client creates it.
  @internal
  AgentWorkflow(this._context);

  final ClientContext _context;

  /// The workflow draft as a map ([Workflow.document]), its `revision`, and
  /// the published version.
  ///
  /// An agent with no workflow gives `document` `null` and `revision` 0.
  /// Needs `agents:read`.
  Future<Workflow> get(Object agentId, {RequestOptions? options}) => _context
      .call(_request(agentWorkflowGet, agentId, options), _parseWorkflow);

  /// [get], returning the HTTP response too.
  Future<RawResponse<Workflow>> getWithResponse(
    Object agentId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _request(agentWorkflowGet, agentId, options), _parseWorkflow);

  /// Replaces the draft with [document] (`workflow.nodes`, `workflow.edges`,
  /// `dynamic_variables`).
  ///
  /// [revision] is the one you last read with [get] (0 for a new workflow).
  /// If the draft changed since, [ConflictException] is thrown ("The
  /// workflow was changed elsewhere, reload and try again") and nothing is
  /// saved: read it again and reapply your change. The document is sent as
  /// JSON text, as written; the API checks it fully at [publish]. A value
  /// JSON can't hold (NaN, infinity, a `DateTime`, any other object, nesting
  /// too deep) throws [UsageException] and nothing is sent. Calls keep
  /// running the published version until you publish. Needs `agents:write`.
  /// A lost response is not retried, because the draft may have been saved.
  Future<Workflow> saveDraft(
    Object agentId,
    Map<String, Object?> document, {
    required int revision,
    RequestOptions? options,
  }) =>
      _context.call(
          _saveDraft(agentId, document, revision, options), _parseWorkflow);

  /// [saveDraft], returning the HTTP response too.
  Future<RawResponse<Workflow>> saveDraftWithResponse(
    Object agentId,
    Map<String, Object?> document, {
    required int revision,
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _saveDraft(agentId, document, revision, options), _parseWorkflow);

  ApiRequest _saveDraft(
    Object agentId,
    Map<String, Object?> document,
    int revision,
    RequestOptions? options,
  ) =>
      _request(agentWorkflowSaveDraft, agentId, options,
          json: _draftBody(document, revision));

  /// Checks the draft and makes it the version new calls run; calls already
  /// running keep theirs.
  ///
  /// [revision] is the draft revision you checked. If the draft changed
  /// since, [ConflictException] is thrown ("The workflow was changed
  /// elsewhere, reload and try again") and nothing is published. A finding
  /// with level `error` gives `published` `false` and changes nothing. Needs
  /// `agents:write`. A lost response is not retried, because it may have
  /// been published.
  Future<WorkflowPublishResult> publish(
    Object agentId, {
    required int revision,
    RequestOptions? options,
  }) =>
      _context.call(_publish(agentId, revision, options), _parsePublish);

  /// [publish], returning the HTTP response too.
  Future<RawResponse<WorkflowPublishResult>> publishWithResponse(
    Object agentId, {
    required int revision,
    RequestOptions? options,
  }) =>
      _context.callRaw(_publish(agentId, revision, options), _parsePublish);

  ApiRequest _publish(Object agentId, int revision, RequestOptions? options) =>
      _request(agentWorkflowPublish, agentId, options,
          json: {'revision': revision});

  /// Sets the draft back to the published version; with nothing published,
  /// the workflow is removed.
  ///
  /// Needs `agents:write`. A lost response is not retried, because the
  /// draft may have been discarded.
  Future<Workflow> discard(Object agentId, {RequestOptions? options}) =>
      _context.call(
          _request(agentWorkflowDiscard, agentId, options), _parseWorkflow);

  /// [discard], returning the HTTP response too.
  Future<RawResponse<Workflow>> discardWithResponse(
    Object agentId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _request(agentWorkflowDiscard, agentId, options), _parseWorkflow);

  /// Removes the draft, the published version and their history; new calls
  /// run without a workflow.
  ///
  /// Removing when there is none succeeds too. Needs `agents:write`.
  Future<WorkflowRemoved> remove(Object agentId, {RequestOptions? options}) =>
      _context.call(
          _request(agentWorkflowRemove, agentId, options), _parseRemoved);

  /// [remove], returning the HTTP response too.
  Future<RawResponse<WorkflowRemoved>> removeWithResponse(
    Object agentId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _request(agentWorkflowRemove, agentId, options), _parseRemoved);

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
