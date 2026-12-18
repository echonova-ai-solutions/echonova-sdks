/**
 * Agents: create, list, change, compare, copy, archive and restore them, and run live
 * sessions with them. Management needs `agents:read` for reads and `agents:write` for
 * changes; sessions need `agents:talk`.
 */

import { UsageError } from '../errors.js';
import { APIPromise } from '../core/api-promise.js';
import { OPS } from '../core/operations.js';
import type { PagePromise } from '../core/pagination.js';
import type { Agent, AgentComparison, AgentSummary } from '../types/agent-models.js';
import type { CreateAgentParams, DuplicateAgentParams, ListAgentsParams, UpdateAgentParams } from '../types/agent-params.js';
import type { ActiveAgentSession, AgentSessionDetail, StartedAgentSession } from '../types/models.js';
import type { IdempotentRequestOptions, ListSessionsParams, RequestOptions, StartSessionParams } from '../types/params.js';
import { AgentConversations, AgentTestRuns } from './agent-conversations.js';
import { AgentKnowledge } from './agent-knowledge.js';
import { AgentClientTools, AgentGreetingPresets, AgentVariablesResource, AgentWidget } from './agent-settings.js';
import { AgentTools } from './agent-tools.js';
import { AgentWorkflow } from './agent-workflow.js';
import { agentIdOf, APIResource, compact, listOf, model, type AgentRef, type ClientContext } from './resource.js';

const parseDetail = model<AgentSessionDetail>('AgentSession', ['id', 'status']);
const parseActive = model<ActiveAgentSession>('ActiveAgentSession', ['id', 'status']);
const parseStarted = model<StartedAgentSession>('StartedAgentSession', ['id', 'status', 'token']);
const parseAgent = model<Agent>('Agent', ['id']);
const parseSummary = model<AgentSummary>('AgentSummary', ['id']);
const parseComparison = model<AgentComparison>('AgentComparison');

/** The body fields of each write, by their API names: only these, and only when set, are sent. */
const CREATE_FIELDS = ['name', 'description', 'systemPrompt', 'firstMessage', 'variables', 'voices', 'llmModel'] as const;
const UPDATE_FIELDS = [
  'name',
  'description',
  'systemPrompt',
  'firstMessage',
  'greetingMode',
  'variables',
  'voices',
  'llmModel',
  'llmTemperature',
  'llmReasoningEffort',
  'settings',
  'rag',
  'dbTools',
  'soundTags',
  'fillers',
  'interruption',
  'opening',
  'variablesOnMissing',
  'callsOffered',
  'avatar',
] as const;

/**
 * The fields the caller set. A top-level field left out (or `undefined`/`null`) isn't sent; nested
 * values go as given, so a `null` inside `settings` is sent as JSON null and removes that cap.
 */
function body<P extends object>(params: P, names: readonly (keyof P & string)[]): Record<string, unknown> {
  const source = (params ?? {}) as Record<string, unknown>;
  return compact(Object.fromEntries(names.map((name) => [name, source[name]])));
}

/** `console.log(session)` in Node shows the token as `[secret]`; JSON keeps it, to hand to the joining client. */
function hideToken(session: StartedAgentSession): StartedAgentSession {
  Object.defineProperty(session, Symbol.for('nodejs.util.inspect.custom'), {
    value: () => ({ ...session, token: '[secret]' }),
  });
  return session;
}

export class AgentSessions extends APIResource {
  /**
   * Start a voice or chat session and get its room token and address.
   *
   * The token is sent only in this response: hand it to the client that joins
   * and keep it out of logs. Uses workspace credits; the agent's own chat and
   * call limits apply.
   *
   * Every call sends an `Idempotency-Key`, so it is retried safely after a lost
   * response or a server error: the API answers a repeat with the same session
   * and token. Pass your own `idempotencyKey` to repeat a start yourself, within
   * 10 minutes; after that it starts a new session. A busy agent throws
   * `ConcurrencyLimitError` and isn't retried: try again after its `retryAfter`.
   */
  start(agentId: AgentRef, params: StartSessionParams = {}, options?: IdempotentRequestOptions): APIPromise<StartedAgentSession> {
    const json = compact({
      channel: params.channel,
      language: params.language,
      variables: params.variables,
      first_message: params.firstMessage,
      idle_timeout_seconds: params.idleTimeoutSeconds,
      max_pause_seconds: params.maxPauseSeconds,
      client_tools: params.clientTools,
      call_type: params.callType,
      draft_workflow: params.draftWorkflow,
    });
    return this._idempotent(
      OPS.agentSessionsStart,
      { path: { agentId }, json, parse: (data, meta) => hideToken(parseStarted(data, meta)) },
      options,
    );
  }

  /**
   * The agent's open sessions, newest first: end the ones you no longer use. Only
   * sessions started through the API or the portal; phone calls and website widgets
   * aren't listed.
   */
  list(agentId: AgentRef, params: ListSessionsParams = {}, options?: RequestOptions): APIPromise<ActiveAgentSession[]> {
    return this._request(
      OPS.agentSessionsList,
      {
        path: { agentId },
        query: { status: params.status ?? 'active' },
        parse: listOf('ActiveAgentSession', parseActive),
      },
      options,
    );
  }

  /** The session's status, what it started with and why it ended. The token is never returned again. */
  get(agentId: AgentRef, sessionId: string, options?: RequestOptions): APIPromise<AgentSessionDetail> {
    return this._request(OPS.agentSessionsGet, { path: { agentId, sessionId }, parse: parseDetail }, options);
  }

  /** End the session and close its room. Ending a session that already ended returns its final status, so it is safe to call again. */
  end(agentId: AgentRef, sessionId: string, options?: RequestOptions): APIPromise<AgentSessionDetail> {
    return this._request(OPS.agentSessionsEnd, { path: { agentId, sessionId }, parse: parseDetail }, options);
  }
}

export class Agents extends APIResource {
  readonly sessions: AgentSessions;
  /** The agent's conversations on every channel: list, read, transcript and recording. */
  readonly conversations: AgentConversations;
  /** The agent's test runs. */
  readonly testRuns: AgentTestRuns;
  /** The sources the agent answers from, and how it searches them. */
  readonly knowledge: AgentKnowledge;
  /** The built-in tools and the workspace tools attached to the agent. */
  readonly tools: AgentTools;
  /** The agent's workflow: its draft, published version and history. */
  readonly workflow: AgentWorkflow;
  /** The tools the app that joins a call runs. */
  readonly clientTools: AgentClientTools;
  /** The saved opening lines, per language. */
  readonly greetingPresets: AgentGreetingPresets;
  /** Where the agent's variables are used, and renaming them. */
  readonly variables: AgentVariablesResource;
  /** The agent's website widget settings. */
  readonly widget: AgentWidget;

  constructor(client: ClientContext) {
    super(client);
    this.sessions = new AgentSessions(client);
    this.conversations = new AgentConversations(client);
    this.testRuns = new AgentTestRuns(client);
    this.knowledge = new AgentKnowledge(client);
    this.tools = new AgentTools(client);
    this.workflow = new AgentWorkflow(client);
    this.clientTools = new AgentClientTools(client);
    this.greetingPresets = new AgentGreetingPresets(client);
    this.variables = new AgentVariablesResource(client);
    this.widget = new AgentWidget(client);
  }

  /**
   * List agents, last changed first. `await` it for one page, or `for await` over it to walk
   * every page. Without `status` it lists every agent that isn't archived; `q` matches part of
   * the name. Needs `agents:read`.
   */
  list(params: ListAgentsParams = {}, options?: RequestOptions): PagePromise<AgentSummary> {
    const { offset, limit, status, q } = params;
    return this._list(OPS.agentsList, parseSummary, { offset, limit }, options, { status, q });
  }

  /** Get an agent with all its settings. Needs `agents:read`. */
  get(agentId: AgentRef, options?: RequestOptions): APIPromise<Agent> {
    return this._request(OPS.agentsGet, { path: { agentId }, parse: parseAgent }, options);
  }

  /**
   * Create an agent. Needs `agents:write`. `voices` come from `agentVoices.list()` and
   * `llmModel` from `llm.models()`.
   *
   * Every call sends an `Idempotency-Key`, so a lost response is retried without making a
   * second agent; pass your own `idempotencyKey` to repeat a create yourself. While an earlier
   * request with the same key still runs, it sends the call again every 5 s, for up to
   * `waitTimeout` (20 minutes by default, and never past `deadline`).
   */
  create(params: CreateAgentParams, options?: IdempotentRequestOptions): APIPromise<Agent> {
    return this._idempotent(OPS.agentsCreate, { json: body(params, CREATE_FIELDS), parse: parseAgent }, options);
  }

  /**
   * Change an agent: only the fields you set are sent, the rest keep their value. Needs
   * `agents:write`.
   *
   * An empty `description` or `firstMessage` clears it; a `null` inside `settings` limits removes
   * that cap. `variables` and `voices` replace the whole list. Linking databases (`dbTools`) also
   * needs Manage tools for the key's creator. A lost response is not retried, because the change
   * may have been made.
   */
  update(agentId: AgentRef, params: UpdateAgentParams, options?: RequestOptions): APIPromise<Agent> {
    return this._request(OPS.agentsUpdate, { path: { agentId }, json: body(params, UPDATE_FIELDS), parse: parseAgent }, options);
  }

  /**
   * Compare 2 to 4 agents side by side, with their numbers for the last 30 days. Takes a list of
   * agent IDs or agents, sent as one comma-separated `ids`. Needs `agents:read`.
   */
  compare(ids: readonly AgentRef[], options?: RequestOptions): APIPromise<AgentComparison> {
    const send = async () => {
      if (!Array.isArray(ids)) throw new UsageError('ids must be a list of agent IDs or agents');
      const query = { ids: ids.map((agent) => agentIdOf(agent)).join(',') }; // the API takes one comma-separated value
      return this._send(OPS.agentsCompare, { query, parse: parseComparison }, options);
    };
    return new APIPromise(send());
  }

  /**
   * Copy an agent; without `name` the copy is the original's name with (copy) added. Needs
   * `agents:write`. Every call sends an `Idempotency-Key`, so a lost response is retried without
   * making a second copy. `idempotencyKey` and `waitTimeout` work as in `create()`.
   */
  duplicate(agentId: AgentRef, params: DuplicateAgentParams = {}, options?: IdempotentRequestOptions): APIPromise<Agent> {
    // The body is required: {} names the copy after the original.
    const json = compact({ name: params.name });
    return this._idempotent(OPS.agentsDuplicate, { path: { agentId }, json, parse: parseAgent }, options);
  }

  /** Archive an agent: it answers on no channel until restored, and nothing is deleted. Needs `agents:write`. */
  archive(agentId: AgentRef, options?: RequestOptions): APIPromise<Agent> {
    return this._request(OPS.agentsArchive, { path: { agentId }, parse: parseAgent }, options);
  }

  /** Restore an archived agent. Needs `agents:write`. */
  restore(agentId: AgentRef, options?: RequestOptions): APIPromise<Agent> {
    return this._request(OPS.agentsRestore, { path: { agentId }, parse: parseAgent }, options);
  }
}
