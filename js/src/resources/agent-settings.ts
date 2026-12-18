/**
 * An agent's client tools, greeting presets and variables (each change answers with the whole
 * list), and its widget. Reads need `agents:read`, changes `agents:write`.
 */

import type { APIPromise } from '../core/api-promise.js';
import { OPS } from '../core/operations.js';
import type { ResponseMeta } from '../core/http.js';
import type {
  Agent,
  AgentWidgetSettings,
  ClientToolDefinition,
  GreetingPreset,
  VariableUsage,
} from '../types/agent-models.js';
import type {
  ClientToolParams,
  GreetingPresetParams,
  RenameVariableParams,
  UpdateClientToolParams,
} from '../types/agent-params.js';
import type { APIResult } from '../types/models.js';
import type { RequestOptions } from '../types/params.js';
import { APIResource, compact, listOf, model, type AgentRef } from './resource.js';

const parseTools = listOf('ClientToolDefinition', model<ClientToolDefinition>('ClientToolDefinition'));
// A preset from the preset routes carries `requestId`; one inside an `Agent` doesn't.
const parsePresets = listOf('GreetingPreset', model<GreetingPreset & APIResult>('GreetingPreset'));
const parseUsage = listOf('VariableUsage', model<VariableUsage>('VariableUsage'));
const parseAgent = model<Agent>('Agent', ['id']);
const parseWidgetSettings = model<AgentWidgetSettings>('AgentWidgetSettings');

/** The API answers null for an agent that has no widget yet. */
function parseWidget(data: unknown, meta: ResponseMeta): AgentWidgetSettings | null {
  return data === null ? null : parseWidgetSettings(data, meta);
}

export class AgentClientTools extends APIResource {
  /** The tools your app runs during a call: the agent asks your app over the call's room. Needs `agents:read`. */
  list(agentId: AgentRef, options?: RequestOptions): APIPromise<ClientToolDefinition[]> {
    return this._request(OPS.agentClientToolsList, { path: { agentId }, parse: parseTools }, options);
  }

  /**
   * Add a tool your app runs, and get the agent's whole list of client tools back.
   *
   * `name` must not be used by another of the agent's tools. `description` tells the model when
   * to use it. With `expectsResponse` false the agent goes on at once; otherwise it waits
   * `timeoutSeconds` for the answer. `assignments` save answer fields into the agent's state
   * variables. Needs `agents:write`, and the key's creator also needs Manage tools. A lost
   * response is not retried, because the tool may have been added.
   */
  create(agentId: AgentRef, params: ClientToolParams, options?: RequestOptions): APIPromise<ClientToolDefinition[]> {
    const { name, description, parameters, expectsResponse, timeoutSeconds, assignments } = params;
    const json = compact({ name, description, parameters, expectsResponse, timeoutSeconds, assignments });
    return this._request(OPS.agentClientToolsCreate, { path: { agentId }, json, parse: parseTools }, options);
  }

  /**
   * Change the client tool `name`, and get the whole list back. Fields left out keep their value.
   *
   * `newName` renames it. Needs `agents:write`, and the key's creator also needs Manage tools.
   * A lost response is not retried, because the change may have been made.
   */
  update(
    agentId: AgentRef,
    name: string,
    params: UpdateClientToolParams,
    options?: RequestOptions,
  ): APIPromise<ClientToolDefinition[]> {
    const { newName, description, parameters, expectsResponse, timeoutSeconds, assignments } = params;
    const json = compact({ name: newName, description, parameters, expectsResponse, timeoutSeconds, assignments });
    return this._request(OPS.agentClientToolsUpdate, { path: { agentId, name }, json, parse: parseTools }, options);
  }

  /**
   * Remove the client tool `name`, and get the whole list back; calls already running keep theirs.
   *
   * Needs `agents:write`, and the key's creator also needs Manage tools.
   */
  remove(agentId: AgentRef, name: string, options?: RequestOptions): APIPromise<ClientToolDefinition[]> {
    return this._request(OPS.agentClientToolsRemove, { path: { agentId, name }, parse: parseTools }, options);
  }
}

export class AgentGreetingPresets extends APIResource {
  /** The saved opening lines, one text per language, with the default marked. Needs `agents:read`. */
  list(agentId: AgentRef, options?: RequestOptions): APIPromise<Array<GreetingPreset & APIResult>> {
    return this._request(OPS.agentGreetingPresetsList, { path: { agentId }, parse: parsePresets }, options);
  }

  /**
   * Create or replace the preset `key`, and get the whole list back.
   *
   * `texts` is the opening line per language, such as `{ ar: 'أهلا {{ customer_name }}' }`,
   * sent as given; `{{ variables }}` are filled at the start of the call. `isDefault` uses it
   * when a start call names no opening; a new default clears the old one. Start calls name it
   * by `key`. Needs `agents:write`. A lost response is not retried, because it may have been saved.
   */
  put(
    agentId: AgentRef,
    key: string,
    params: GreetingPresetParams,
    options?: RequestOptions,
  ): APIPromise<Array<GreetingPreset & APIResult>> {
    const json = compact({ texts: params.texts, isDefault: params.isDefault });
    return this._request(OPS.agentGreetingPresetsPut, { path: { agentId, key }, json, parse: parsePresets }, options);
  }

  /**
   * Remove the preset `key`, and get the whole list back. Needs `agents:write`.
   *
   * A later start call that names it fails with `preset_not_found`.
   */
  remove(agentId: AgentRef, key: string, options?: RequestOptions): APIPromise<Array<GreetingPreset & APIResult>> {
    return this._request(OPS.agentGreetingPresetsRemove, { path: { agentId, key }, parse: parsePresets }, options);
  }
}

/** `client.agents.variables`. Named apart from `AgentVariables`, the values a session starts with. */
export class AgentVariablesResource extends APIResource {
  /**
   * Every declared variable of the agent, with the places that use it. Needs `agents:read`.
   *
   * Read it before `rename()`: workspace tools are shared, so a rename doesn't change them.
   */
  usage(agentId: AgentRef, options?: RequestOptions): APIPromise<VariableUsage[]> {
    return this._request(OPS.agentVariablesUsage, { path: { agentId }, parse: parseUsage }, options);
  }

  /**
   * Rename the variable `name` to `to`, and get the agent back.
   *
   * Every `{{ name }}` in the agent's instructions, openings, client tools and workflow draft is
   * rewritten; workspace tools are not (`usage()` names the ones that use it). An archived agent
   * can't be changed. Needs `agents:write`. A lost response is not retried, because it may have
   * been renamed.
   */
  rename(agentId: AgentRef, name: string, params: RenameVariableParams, options?: RequestOptions): APIPromise<Agent> {
    const json = { to: params.to };
    return this._request(OPS.agentVariablesRename, { path: { agentId, name }, json, parse: parseAgent }, options);
  }
}

export class AgentWidget extends APIResource {
  /**
   * The agent's website widget settings, or null when it has no widget yet. Needs `agents:read`.
   *
   * `publicId` is what the embed snippet and `widgets.createTicket()` take.
   */
  get(agentId: AgentRef, options?: RequestOptions): APIPromise<AgentWidgetSettings | null> {
    return this._request(OPS.agentWidgetGet, { path: { agentId }, parse: parseWidget }, options);
  }
}
