/**
 * What an agent can be built from: the voices it can speak with and the language models it can
 * think with. Every call needs `agents:read`.
 */

import type { APIPromise } from '../core/api-promise.js';
import { OPS } from '../core/operations.js';
import type { PagePromise } from '../core/pagination.js';
import type { AgentVoice, LlmEstimate, LlmModel } from '../types/agent-models.js';
import type { ListAgentVoicesParams, LlmEstimateParams } from '../types/agent-params.js';
import type { RequestOptions } from '../types/params.js';
import { APIResource, listOf, model } from './resource.js';

const parseVoice = model<AgentVoice>('AgentVoice', ['id']);
const parseModels = listOf('LlmModel', model<LlmModel>('LlmModel'));
const parseEstimate = model<LlmEstimate>('LlmEstimate');

export class AgentVoices extends APIResource {
  /**
   * The active EchoNova voices and this workspace's cloned voices. Needs `agents:read`.
   *
   * Pass a voice's `id` as `voiceId` in an agent's `voices`. `dialect`, `gender` and `q` (part of
   * the name) narrow the list; the dialects are the ones the API knows, so read them from the
   * voices themselves. `await` it for one page, or `for await` over it to walk every page.
   */
  list(params: ListAgentVoicesParams = {}, options?: RequestOptions): PagePromise<AgentVoice> {
    const { offset, limit, dialect, gender, q } = params;
    return this._list(OPS.agentVoicesList, parseVoice, { offset, limit }, options, { dialect, gender, q });
  }
}

export class Llm extends APIResource {
  /**
   * The language models an agent can think with. Needs `agents:read`.
   *
   * Pass a model's `model` as `llmModel` when you create or update an agent, or to `estimate()`.
   */
  models(options?: RequestOptions): APIPromise<LlmModel[]> {
    return this._request(OPS.llmModels, { parse: parseModels }, options);
  }

  /**
   * What one model costs this workspace in credits: per minute of a voice call and per million
   * tokens.
   *
   * Prices are null when the workspace has no usable rate card. Needs `agents:read`.
   */
  estimate(params: LlmEstimateParams, options?: RequestOptions): APIPromise<LlmEstimate> {
    return this._request(OPS.llmEstimate, { query: { model: params.model }, parse: parseEstimate }, options);
  }
}
