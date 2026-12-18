/**
 * The tools on an agent: the built-in ones, and the workspace tools attached to it. Reads need
 * `agents:read`; changes need `agents:write`, and the key's creator also needs Manage tools.
 */

import { UsageError } from '../errors.js';
import { APIPromise } from '../core/api-promise.js';
import { OPS, type Operation } from '../core/operations.js';
import type { AgentToolList } from '../types/agent-models.js';
import type { ToolAssignmentInput } from '../types/agent-params.js';
import type { RequestOptions } from '../types/params.js';
import { APIResource, model, type AgentRef } from './resource.js';

const parseTools = model<AgentToolList>('AgentToolList');

/** The body of attach and detach. A bare string is refused, as `agents.compare` does. */
function toolIdsBody(toolIds: readonly string[]): { toolIds: string[] } {
  if (!Array.isArray(toolIds) || toolIds.some((id) => typeof id !== 'string')) {
    throw new UsageError('toolIds must be a list of tool IDs');
  }
  return { toolIds: [...toolIds] };
}

export class AgentTools extends APIResource {
  /**
   * The built-in tools with whether each is on, and the workspace tools attached. Needs
   * `agents:read`. Tool URLs and credentials are never returned here.
   */
  list(agentId: AgentRef, options?: RequestOptions): APIPromise<AgentToolList> {
    return this._request(OPS.agentToolsList, { path: { agentId }, parse: parseTools }, options);
  }

  /**
   * Attach workspace tools (IDs from `tools.list()`) to the agent; tools already attached stay.
   *
   * If any ID is unknown, nothing is attached. Needs `agents:write`, and the key's creator also
   * needs Manage tools.
   */
  attach(agentId: AgentRef, toolIds: readonly string[], options?: RequestOptions): APIPromise<AgentToolList> {
    return this.#ids(OPS.agentToolsAttach, agentId, toolIds, options);
  }

  /**
   * Detach tools from the agent; IDs that aren't attached are ignored, and the tools stay in the
   * workspace. Needs `agents:write`, and the key's creator also needs Manage tools.
   */
  detach(agentId: AgentRef, toolIds: readonly string[], options?: RequestOptions): APIPromise<AgentToolList> {
    return this.#ids(OPS.agentToolsDetach, agentId, toolIds, options);
  }

  /**
   * Replace what an attached tool's answer saves into the agent's state variables; `[]` removes
   * them all.
   *
   * After the tool's successful call, each `path` (such as `order.status`) of its answer is saved
   * into the state variable `variable`. Needs `agents:write`, and the key's creator also needs
   * Manage tools. A lost response is not retried, because the change may have been made.
   */
  setAssignments(
    agentId: AgentRef,
    toolId: string,
    assignments: readonly ToolAssignmentInput[],
    options?: RequestOptions,
  ): APIPromise<AgentToolList> {
    return this._request(
      OPS.agentToolsSetAssignments,
      { path: { agentId, toolId }, json: { assignments }, parse: parseTools },
      options,
    );
  }

  #ids(
    operation: Operation,
    agentId: AgentRef,
    toolIds: readonly string[],
    options?: RequestOptions,
  ): APIPromise<AgentToolList> {
    const send = async () =>
      this._send(operation, { path: { agentId }, json: toolIdsBody(toolIds), parse: parseTools }, options);
    return new APIPromise(send());
  }
}
