/**
 * An agent's workflow: read the draft, save it, publish it, discard it or remove it. Reads need
 * `agents:read`, changes `agents:write`.
 */

import { UsageError } from '../errors.js';
import { APIPromise } from '../core/api-promise.js';
import type { ResponseMeta } from '../core/http.js';
import { OPS } from '../core/operations.js';
import type { Workflow, WorkflowPublishResult, WorkflowRemoved } from '../types/agent-models.js';
import type { PublishWorkflowParams, SaveWorkflowDraftParams } from '../types/agent-params.js';
import type { RequestOptions } from '../types/params.js';
import { APIResource, model, type AgentRef } from './resource.js';

const parseFields = model<Record<string, unknown>>('Workflow');
const parsePublish = model<WorkflowPublishResult>('WorkflowPublishResult');
const parseRemoved = model<WorkflowRemoved>('WorkflowRemoved');

function isPlainObject(value: unknown): value is Record<string, unknown> {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) return false;
  const prototype = Object.getPrototypeOf(value);
  return prototype === Object.prototype || prototype === null;
}

/** The document's JSON text, parsed. Text that isn't a JSON object gives `{}`: `raw` keeps it. */
function documentOf(value: unknown): Record<string, unknown> | null {
  if (value === null) return null;
  if (isPlainObject(value)) return { ...value };
  if (typeof value !== 'string') return {};
  try {
    const parsed: unknown = JSON.parse(value);
    return isPlainObject(parsed) ? parsed : {};
  } catch {
    return {};
  }
}

/** A workflow, with `document` parsed and the JSON as received kept in `raw`, out of `JSON.stringify`. */
function parseWorkflow(data: unknown, meta: ResponseMeta): Workflow {
  const fields = parseFields(data, meta);
  const received = data as Record<string, unknown>;
  const workflow = 'document' in received ? { ...fields, document: documentOf(received['document']) } : { ...fields };
  Object.defineProperty(workflow, 'raw', { value: Object.freeze({ ...received }) });
  return workflow as unknown as Workflow;
}

function kindOf(value: unknown): string {
  if (value === undefined) return 'undefined';
  if (typeof value === 'number') return String(value);
  if (typeof value === 'function') return 'a function';
  if (typeof value === 'symbol') return 'a symbol';
  if (typeof value === 'bigint') return 'a bigint';
  if (typeof value === 'string') return 'a string';
  if (typeof value === 'boolean') return 'a boolean';
  if (value === null) return 'null';
  if (Array.isArray(value)) return 'a list';
  if (value instanceof Date) return 'a Date (send its ISO 8601 text)';
  return `a ${Object.prototype.toString.call(value).slice(8, -1)}`;
}

/** Refuse what `JSON.stringify` would change without a word: it writes null for NaN and drops undefined and symbol keys. */
function checkJson(value: unknown, where: string, parents: Set<object>): void {
  if (value === null || typeof value === 'string' || typeof value === 'boolean') return;
  if (typeof value === 'number' && Number.isFinite(value)) return;
  if (Array.isArray(value) || isPlainObject(value)) {
    if (parents.has(value)) throw new UsageError(`document must hold only JSON values: ${where} contains itself`);
    parents.add(value);
    if (Array.isArray(value)) {
      for (let index = 0; index < value.length; index += 1) checkJson(value[index], `${where}[${index}]`, parents);
    } else {
      if (Object.getOwnPropertySymbols(value).length > 0) {
        throw new UsageError(`document must hold only JSON values: ${where} has a symbol key`);
      }
      for (const [key, item] of Object.entries(value)) checkJson(item, `${where}.${key}`, parents);
    }
    parents.delete(value);
    return;
  }
  throw new UsageError(`document must hold only JSON values: ${where} is ${kindOf(value)}`);
}

/** The document as compact JSON text, keys and values as written: they are the caller's data, not field names. */
function draftBody(document: Record<string, unknown>, revision: number): { document: string; revision: number } {
  if (!isPlainObject(document)) throw new UsageError(`document must be an object, got ${kindOf(document)}`);
  try {
    checkJson(document, 'document', new Set());
    return { document: JSON.stringify(document), revision };
  } catch (error) {
    // The checks and JSON.stringify recurse: a document nested deeper than the stack overflows it.
    if (error instanceof RangeError) throw new UsageError('document must hold only JSON values: it is nested too deep');
    throw error;
  }
}

export class AgentWorkflow extends APIResource {
  /**
   * The workflow draft as an object (`document`), its `revision`, and the published version.
   *
   * An agent with no workflow gives `document` null and `revision` 0. Needs `agents:read`.
   */
  get(agentId: AgentRef, options?: RequestOptions): APIPromise<Workflow> {
    return this._request(OPS.agentWorkflowGet, { path: { agentId }, parse: parseWorkflow }, options);
  }

  /**
   * Replace the draft with `document` (`workflow.nodes`, `workflow.edges`, `dynamic_variables`).
   *
   * `revision` is the one you last read with `get()` (0 for a new workflow). If the draft
   * changed since, `ConflictError` is thrown ("The workflow was changed elsewhere, reload and
   * try again") and nothing is saved: read it again and reapply your change. The document is
   * sent as JSON text, as written; the API checks it fully at `publish()`. A value JSON can't
   * hold (NaN, `undefined`, a `Date`, a function, a symbol key, nesting too deep, ...) throws
   * `UsageError` and nothing is sent. Calls keep running the published version until you
   * publish. Needs `agents:write`. A lost response is not retried, because the draft may have
   * been saved.
   */
  saveDraft(
    agentId: AgentRef,
    document: Record<string, unknown>,
    params: SaveWorkflowDraftParams,
    options?: RequestOptions,
  ): APIPromise<Workflow> {
    const send = async () =>
      this._send(
        OPS.agentWorkflowSaveDraft,
        { path: { agentId }, json: draftBody(document, params.revision), parse: parseWorkflow },
        options,
      );
    return new APIPromise(send());
  }

  /**
   * Check the draft and make it the version new calls run; calls already running keep theirs.
   *
   * `revision` is the draft revision you checked. If the draft changed since, `ConflictError`
   * is thrown ("The workflow was changed elsewhere, reload and try again") and nothing is
   * published. A finding with level `error` gives `published` false and changes nothing. Needs
   * `agents:write`. A lost response is not retried, because it may have been published.
   */
  publish(agentId: AgentRef, params: PublishWorkflowParams, options?: RequestOptions): APIPromise<WorkflowPublishResult> {
    const json = { revision: params.revision };
    return this._request(OPS.agentWorkflowPublish, { path: { agentId }, json, parse: parsePublish }, options);
  }

  /**
   * Set the draft back to the published version; with nothing published, the workflow is removed.
   *
   * Needs `agents:write`. A lost response is not retried, because the draft may have been discarded.
   */
  discard(agentId: AgentRef, options?: RequestOptions): APIPromise<Workflow> {
    return this._request(OPS.agentWorkflowDiscard, { path: { agentId }, parse: parseWorkflow }, options);
  }

  /**
   * Remove the draft, the published version and their history; new calls run without a workflow.
   *
   * Removing when there is none succeeds too. Needs `agents:write`.
   */
  remove(agentId: AgentRef, options?: RequestOptions): APIPromise<WorkflowRemoved> {
    return this._request(OPS.agentWorkflowRemove, { path: { agentId }, parse: parseRemoved }, options);
  }
}
