/**
 * An agent's knowledge: the sources it answers from, and how it searches them. Reads need
 * `agents:read`, changes `agents:write`.
 */

import type { APIPromise } from '../core/api-promise.js';
import { OPS } from '../core/operations.js';
import type { KnowledgeItem, RagSettings } from '../types/agent-models.js';
import type { RagParams, TextKnowledgeParams, WebKnowledgeParams } from '../types/agent-params.js';
import type { RequestOptions } from '../types/params.js';
import { APIResource, compact, listOf, model, type AgentRef } from './resource.js';

const parseItem = model<KnowledgeItem>('KnowledgeItem', ['id']);
const parseRag = model<RagSettings>('RagSettings');

export class AgentKnowledge extends APIResource {
  /** The folders and sources the agent answers from, with each source's indexing status. Needs `agents:read`. */
  list(agentId: AgentRef, options?: RequestOptions): APIPromise<KnowledgeItem[]> {
    return this._request(
      OPS.agentKnowledgeList,
      { path: { agentId }, parse: listOf('KnowledgeItem', parseItem) },
      options,
    );
  }

  /**
   * Add a text source to the workspace knowledge and to this agent. Needs `agents:write`.
   *
   * It is indexed in the background: `list()` shows its status. Indexing uses workspace
   * credits, and an API key's credit limit doesn't cap it.
   */
  addText(agentId: AgentRef, params: TextKnowledgeParams, options?: RequestOptions): APIPromise<KnowledgeItem> {
    const json = compact({ name: params.name, content: params.content });
    return this._request(OPS.agentKnowledgeAddText, { path: { agentId }, json, parse: parseItem }, options);
  }

  /**
   * Add a public https page, or a site crawled from it, to the workspace knowledge and to this
   * agent. Needs `agents:write`.
   *
   * `type`: `single_url` (the API's default) reads one page; `website` follows links from it,
   * `depth` links deep and up to `maxUrls` pages. Without `name` the source is named after the
   * URL. It is read in the background and never re-crawled: `list()` shows its status. Indexing
   * uses workspace credits, and an API key's credit limit doesn't cap it.
   */
  addWeb(agentId: AgentRef, params: WebKnowledgeParams, options?: RequestOptions): APIPromise<KnowledgeItem> {
    const { url, name, type, depth, maxUrls } = params;
    const json = compact({ url, name, type, depth, maxUrls });
    return this._request(OPS.agentKnowledgeAddWeb, { path: { agentId }, json, parse: parseItem }, options);
  }

  /**
   * Turn answering from knowledge on or off, and set how it searches. Needs `agents:write`.
   *
   * `topK` is how many passages it reads for each answer; `minSimilarity` (0 to 1) how close a
   * passage must be to the question. Left out, they keep their value. A lost response is not
   * retried, because the change may have been made.
   */
  setRag(agentId: AgentRef, params: RagParams, options?: RequestOptions): APIPromise<RagSettings> {
    const { enabled, topK, minSimilarity } = params;
    const json = compact({ enabled, topK, minSimilarity });
    return this._request(OPS.agentKnowledgeSetRag, { path: { agentId }, json, parse: parseRag }, options);
  }
}
