/**
 * Workspace tools (webhook and OpenAPI), and the vault's secrets and auth connections they refer
 * to by ID. Every call needs the `tools:write` scope on the key, reads included.
 */

import type { APIPromise } from '../core/api-promise.js';
import { OPS } from '../core/operations.js';
import type { PagePromise } from '../core/pagination.js';
import type { AuthConnection, OpenApiPreview, Secret, Tool } from '../types/agent-models.js';
import type { CreateOpenApiToolParams, CreateWebhookToolParams, OpenApiSourceParams } from '../types/agent-params.js';
import type { IdempotentRequestOptions, ListParams, RequestOptions } from '../types/params.js';
import { APIResource, compact, model } from './resource.js';

const parseTool = model<Tool>('Tool', ['id']);
const parsePreview = model<OpenApiPreview>('OpenApiPreview');
const parseSecret = model<Secret>('Secret', ['id']);
const parseConnection = model<AuthConnection>('AuthConnection', ['id']);

export class Tools extends APIResource {
  /**
   * The workspace's tools. `await` it for one page, or `for await` over it to walk every page.
   * Needs `tools:write`. Tools show their URLs and the secret and connection IDs they use, never
   * secret values.
   */
  list(params: ListParams = {}, options?: RequestOptions): PagePromise<Tool> {
    const { offset, limit } = params;
    return this._list(OPS.toolsList, parseTool, { offset, limit }, options);
  }

  /** Get one workspace tool. Needs `tools:write`. */
  get(toolId: string, options?: RequestOptions): APIPromise<Tool> {
    return this._request(OPS.toolsGet, { path: { toolId }, parse: parseTool }, options);
  }

  /**
   * Create a tool that calls one public https URL with the parameters you describe. Needs
   * `tools:write`.
   *
   * `name` must be unique in the workspace. Secret header values and auth connections are
   * referenced by ID, from `secrets.list()` and `authConnections.list()`; plain values that look
   * like credentials are refused. The API can't delete tools.
   *
   * Every call sends an `Idempotency-Key`, so a lost response is retried without making a second
   * tool; pass your own `idempotencyKey` to repeat a create yourself. `waitTimeout` works as in
   * `agents.create()`.
   */
  createWebhook(params: CreateWebhookToolParams, options?: IdempotentRequestOptions): APIPromise<Tool> {
    const { name, description, webhook } = params;
    const json = compact({ name, description, webhook });
    return this._idempotent(OPS.toolsCreateWebhook, { json, parse: parseTool }, options);
  }

  /**
   * Import an OpenAPI document as one tool, with an operation for each endpoint. Needs
   * `tools:write`.
   *
   * Send exactly one of `spec` (the document as an object, sent as given) or `url` (a public
   * https URL). `baseUrlOverride` is the server the tool calls. `includeOperations` picks
   * operations by name (all when left out); `operationEdits` changes one operation's
   * description, fixed values or auth. Check the import first with `previewOpenApi()`.
   *
   * Every call sends an `Idempotency-Key`, so a lost response is retried without making a second
   * tool. `idempotencyKey` and `waitTimeout` work as in `createWebhook()`.
   */
  createOpenApi(params: CreateOpenApiToolParams, options?: IdempotentRequestOptions): APIPromise<Tool> {
    const { name, baseUrlOverride, spec, url, description, includeOperations, authConnectionId, operationEdits } = params;
    const json = compact({ name, baseUrlOverride, spec, url, description, includeOperations, authConnectionId, operationEdits });
    return this._idempotent(OPS.toolsCreateOpenApi, { json, parse: parseTool }, options);
  }

  /**
   * List the operations `createOpenApi()` would import from a document. Nothing is saved. Needs
   * `tools:write`. Send exactly one of `spec` (the document as an object, sent as given) or `url`.
   */
  previewOpenApi(params: OpenApiSourceParams, options?: RequestOptions): APIPromise<OpenApiPreview> {
    const { spec, url, baseUrlOverride } = params;
    const json = compact({ spec, url, baseUrlOverride });
    return this._request(OPS.toolsPreviewOpenApi, { json, parse: parsePreview }, options);
  }
}

export class Secrets extends APIResource {
  /**
   * The secrets in the workspace vault: ID, name and creation time. Needs `tools:write`.
   *
   * Values are never returned; they can only be entered in the portal. Use an ID as a tool's
   * `secretId`. `for await` over the page continues through the next pages.
   */
  list(params: ListParams = {}, options?: RequestOptions): PagePromise<Secret> {
    const { offset, limit } = params;
    return this._list(OPS.secretsList, parseSecret, { offset, limit }, options);
  }
}

export class AuthConnections extends APIResource {
  /**
   * The auth connections in the workspace vault: ID, name, type and creation time. Needs
   * `tools:write`.
   *
   * Credentials are never returned; they can only be entered in the portal. Use an ID as a
   * tool's `connectionId` or `authConnectionId`. `for await` over the page continues through
   * the next pages.
   */
  list(params: ListParams = {}, options?: RequestOptions): PagePromise<AuthConnection> {
    const { offset, limit } = params;
    return this._list(OPS.authConnectionsList, parseConnection, { offset, limit }, options);
  }
}
